package com.clara.miautreino

import org.json.JSONObject
import org.junit.Assert.*
import org.junit.Test

class WidgetSessionCommandsTest {
    private fun fixture(resting: Boolean = false): String {
        val state = JSONObject("""
            {"version":1,"id":"session","started":"2026-12-16T09:00:00Z",
             "workout":{"id":"w","name":"Treino A","exercises":[
               {"id":"a","name":"Agachamento","focus":"Pernas","sets":3},
               {"id":"b","name":"Esteira","focus":"Cardio","durationSeconds":60}]},
             "completed":[1,0],"exerciseIndex":0,
             "performedSets":[{"exerciseId":"a","name":"Agachamento","focus":"Pernas",
               "ordinal":1,"timed":false,"weight":12,"reps":10}],
             "widget":{"name":"Treino A","workoutId":"w","done":0,"total":2,"index":0,
               "rows":[{"id":"a","done":false},{"id":"b","done":false}]}}
        """.trimIndent())
        if (resting) {
            state.put("restEndsAt", "2026-12-16T09:01:00Z")
            state.put("restNotificationId", "alarm-1")
            state.getJSONObject("widget").put("deadline", 123456789L)
        }
        return state.toString()
    }

    @Test fun completionPreservesActualSetsAndDoesNotInventMetrics() {
        val result = WidgetSessionCommands.mutate(fixture(), "done", "a", 1000L)!!
        val state = JSONObject(result.first)
        assertNull(result.second)
        assertEquals(3, state.getJSONArray("completed").getInt(0))
        val display = state.getJSONObject("widget").getJSONArray("rows")
        assertEquals(3, display.getJSONObject(0).getInt("completedSets"))
        assertEquals(3, display.getJSONObject(0).getInt("totalSets"))
        assertEquals(0, display.getJSONObject(1).getInt("completedSets"))
        assertEquals(1, state.getInt("exerciseIndex"))
        val sets = state.getJSONArray("performedSets")
        assertEquals(3, sets.length())
        assertEquals(12, sets.getJSONObject(0).getInt("weight"))
        assertFalse(sets.getJSONObject(1).has("weight"))
        assertFalse(sets.getJSONObject(2).has("reps"))
        assertFalse(state.has("restEndsAt"))
        assertNull(WidgetSessionCommands.mutate(result.first, "done", "a", 2000L))
    }

    @Test fun undoRestoresPartialProgressAndChangesRevision() {
        val before = fixture()
        val marked = WidgetSessionCommands.mutate(before, "done", "a", 1000L)!!.first
        val restored = WidgetSessionCommands.mutate(marked, "undo", "a", 2000L)!!.first
        val state = JSONObject(restored)
        assertEquals(1, state.getJSONArray("completed").getInt(0))
        assertEquals(1, state.getJSONArray("performedSets").length())
        assertNotEquals(WidgetSessionCommands.revision(before), WidgetSessionCommands.revision(restored))
        assertNull(WidgetSessionCommands.mutate(restored, "undo", "a", 3000L))
    }

    @Test fun restSkipDoesNotMarkSetsAndCancelsOnlyMatchingAlarm() {
        val before = fixture(true)
        assertNull(WidgetSessionCommands.mutate(before, "done", "a", 1000L))
        assertNull(WidgetSessionCommands.mutate(before, "skip", "b", 1000L))
        val result = WidgetSessionCommands.mutate(before, "skip", "a", 1000L)!!
        assertEquals("alarm-1", result.second)
        val state = JSONObject(result.first)
        assertEquals(1, state.getJSONArray("completed").getInt(0))
        assertFalse(state.has("restEndsAt"))
    }

    @Test fun pagedCompletionDoesNotMoveCurrentUnfinishedExercise() {
        val state = JSONObject(WidgetSessionCommands.mutate(fixture(), "done", "b", 1000L)!!.first)
        assertEquals(0, state.getInt("exerciseIndex"))
        assertEquals(1, state.getJSONArray("completed").getInt(0))
        assertEquals(1, state.getJSONArray("completed").getInt(1))
    }

    @Test fun restAdjustmentAndExpiryUseSameDeadline() {
        val before = fixture(true)
        val adjusted = WidgetSessionCommands.mutate(before, "plus", "a", 123450000L)!!
        assertEquals("alarm-1", adjusted.second)
        val state = JSONObject(adjusted.first)
        assertEquals(123471789L, state.getJSONObject("widget").getLong("deadline"))
        assertNull(WidgetSessionCommands.mutate(adjusted.first, "expire", "a", 123470000L))
        val expired = JSONObject(WidgetSessionCommands.mutate(adjusted.first, "expire", "a", 123471789L)!!.first)
        assertFalse(expired.has("restEndsAt"))
        assertEquals(1, expired.getJSONArray("completed").getInt(0))
    }

    @Test fun completedTimedExerciseClearsTimerAndUndoRestoresIt() {
        val raw = JSONObject(fixture()).put("timedDeadlines", JSONObject().put("b", "2026-12-16T09:01:00Z"))
        val marked = JSONObject(WidgetSessionCommands.mutate(raw.toString(), "done", "b", 1000L)!!.first)
        assertFalse(marked.getJSONObject("timedDeadlines").has("b"))
        assertEquals(0, marked.getJSONObject("beforeCheck").getInt("b"))
        val undone = JSONObject(WidgetSessionCommands.mutate(marked.toString(), "undo", "b", 2000L)!!.first)
        assertTrue(undone.getJSONObject("timedDeadlines").has("b"))
        assertEquals(0, undone.getJSONArray("completed").getInt(1))
    }

    @Test fun malformedWidgetProjectionCannotMutateSession() {
        val raw = JSONObject(fixture())
        raw.getJSONObject("widget").getJSONArray("rows").getJSONObject(0).put("id", "b")
        assertNull(WidgetSessionCommands.mutate(raw.toString(), "done", "a", 1000L))
    }

    @Test fun completionStoresPriorCountForFlutterUncheck() {
        val state = JSONObject(WidgetSessionCommands.mutate(fixture(), "done", "a", 1000L)!!.first)
        assertEquals(1, state.getJSONObject("beforeCheck").getInt("a"))
    }

    @Test fun finalSeriesRestMovesToNextExerciseWithoutRecordingAnotherSet() {
        val raw = JSONObject(fixture(true))
        raw.getJSONArray("completed").put(0, 3)
        raw.getJSONObject("widget").getJSONArray("rows").getJSONObject(0).put("done", true)
        val result = WidgetSessionCommands.mutate(raw.toString(), "expire", "a", 123456789L)!!
        val state = JSONObject(result.first)
        assertEquals("alarm-1", result.second)
        assertEquals(1, state.getInt("exerciseIndex"))
        assertEquals(3, state.getJSONArray("completed").getInt(0))
        assertEquals(0, state.getJSONArray("completed").getInt(1))
        assertFalse(state.has("restEndsAt"))
        assertNull(WidgetSessionCommands.mutate(result.first, "expire", "a", 123456789L))
    }

    @Test fun minusNeverMakesDeadlineNegativeOrCompletesSet() {
        val now = 123450000L
        val result = WidgetSessionCommands.mutate(fixture(true), "minus", "a", now)!!
        val state = JSONObject(result.first)
        assertEquals(now + 1000L, state.getJSONObject("widget").getLong("deadline"))
        assertEquals(1, state.getJSONArray("completed").getInt(0))
        assertNotEquals("alarm-1", state.getString("restNotificationId"))
        assertNull(WidgetSessionCommands.mutate(result.first, "expire", "a", now))
    }

    @Test fun finalCompletionDoesNotCreateHistoryOrAnotherSession() {
        val first = WidgetSessionCommands.mutate(fixture(), "done", "a", 1000L)!!.first
        val last = JSONObject(WidgetSessionCommands.mutate(first, "done", "b", 2000L)!!.first)
        assertEquals("session", last.getString("id"))
        assertEquals(2, last.getJSONObject("widget").getInt("done"))
        assertFalse(last.has("history"))
    }
}
