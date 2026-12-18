package com.clara.miautreino

import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class WorkoutReminderPhraseTest {
    @Test
    fun persistedRotationUsesEveryPhraseBeforeRepeating() {
        val random = Random(19)
        var previous: String? = null
        var used = emptySet<String>()
        repeat(5) {
            val seen = mutableSetOf<String>()
            repeat(workoutReminderPhrases.size) {
                val next = rotateWorkoutPhrase(previous, used, random)
                assertNotEquals(previous, next.phrase)
                assertTrue(seen.add(next.phrase))
                previous = next.phrase
                used = next.used.toSet()
            }
            assertEquals(workoutReminderPhrases.toSet(), seen)
        }
    }

    @Test
    fun migratesPreviousPhraseAndIgnoresRetiredTexts() {
        val previous = workoutReminderPhrases.first()
        val next = rotateWorkoutPhrase(previous, setOf(previous, "retired"), Random(7))
        assertNotEquals(previous, next.phrase)
        assertEquals(setOf(previous, next.phrase), next.used)
    }

    @Test
    fun neverRepeatsPreviousMessageAndUsesAllOptions() {
        val random = Random(42)
        var last = workoutReminderPhrases.first()
        val seen = mutableSetOf<String>()
        repeat(1000) {
            val next = nextWorkoutPhrase(last, random)
            assertNotEquals(last, next)
            assertTrue(next in workoutReminderPhrases)
            seen.add(next)
            last = next
        }
        assertEquals(workoutReminderPhrases.toSet(), seen)
    }

    @Test
    fun unknownOrMissingPreviousMessageStillSelectsValidPhrase() {
        assertTrue(nextWorkoutPhrase(null, Random(1)) in workoutReminderPhrases)
        assertTrue(nextWorkoutPhrase("old version", Random(1)) in workoutReminderPhrases)
    }
}
