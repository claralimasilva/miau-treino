package com.clara.miautreino

import java.time.LocalDate
import java.time.ZonedDateTime
import java.util.Calendar
import java.util.TimeZone
import org.junit.Assert.assertEquals
import org.junit.Test

class WorkoutReminderTimeTest {
    @Test
    fun earlyMorningWorkoutIsAnnouncedThePreviousEvening() {
        val now = at("America/Fortaleza", 10, 21, 0)
        assertEquals(
            at("America/Fortaleza", 10, 23, 30).timeInMillis,
            nextWorkoutReminderAt(now, 30),
        )
    }

    @Test
    fun missedReminderWaitsForTheNextDay() {
        val now = at("America/Fortaleza", 10, 23, 31)
        assertEquals(
            at("America/Fortaleza", 11, 23, 30).timeInMillis,
            nextWorkoutReminderAt(now, 30),
        )
    }

    @Test
    fun selectedFridayEarlyWorkoutIsAnnouncedOnThursday() {
        val now = at("America/Fortaleza", 10, 21, 0)
        assertEquals(
            at("America/Fortaleza", 10, 23, 30).timeInMillis,
            nextWorkoutReminderAt(now, 30, setOf(5)),
        )
    }

    @Test
    fun skipsUnselectedDays() {
        val now = at("America/Fortaleza", 10, 21, 0)
        assertEquals(
            at("America/Fortaleza", 14, 17, 0).timeInMillis,
            nextWorkoutReminderAt(now, 18 * 60, setOf(1)),
        )
    }

    @Test
    fun skippingMondayLeavesTuesdayReminderAtTheSameLocalTime() {
        val now = at("America/Fortaleza", 14, 15, 0)
        assertEquals(
            at("America/Fortaleza", 15, 17, 0).timeInMillis,
            nextWorkoutReminderAt(now, 18 * 60, setOf(1, 2, 3, 4)) {
                it == LocalDate.of(2026, 12, 14)
            },
        )
    }

    @Test
    fun skippingAnOvernightWorkoutIsKeyedToItsWorkoutDay() {
        val now = at("America/Fortaleza", 13, 21, 0)
        assertEquals(
            at("America/Fortaleza", 14, 23, 30).timeInMillis,
            nextWorkoutReminderAt(now, 30, setOf(1, 2)) {
                it == LocalDate.of(2026, 12, 14)
            },
        )
    }

    @Test
    fun reminderStaysAnHourBeforeWorkoutAcrossDaylightSaving() {
        val zone = java.time.ZoneId.of("America/New_York")
        val now = java.util.GregorianCalendar.from(ZonedDateTime.of(2026, 3, 7, 12, 0, 0, 0, zone))
        val workout = ZonedDateTime.of(2026, 3, 8, 3, 30, 0, 0, zone)
        assertEquals(workout.minusHours(1).toInstant().toEpochMilli(),
            nextWorkoutReminderAt(now, 3 * 60 + 30, setOf(7)))
        assertEquals(1, workout.minusHours(1).hour)
    }

    @Test
    fun aScheduleChangeAfterWorkoutKeepsItsDateInThePriorPlan() {
        val now = at("America/Fortaleza", 14, 18, 0).toInstant().atZone(java.time.ZoneId.of("America/Fortaleza"))
        assertEquals(LocalDate.of(2026, 12, 15), workoutPlanEffectiveDay(now, 18 * 60, 20 * 60, setOf(1), setOf(1)))
        assertEquals(LocalDate.of(2026, 12, 14), workoutPlanEffectiveDay(now, null, 20 * 60, emptySet(), setOf(1)))
        val laterEdit = at("America/Fortaleza", 14, 11, 0).toInstant().atZone(java.time.ZoneId.of("America/Fortaleza"))
        assertEquals(LocalDate.of(2026, 12, 15), workoutPlanEffectiveDay(
            laterEdit, 18 * 60, 18 * 60, setOf(1, 2), setOf(3), true,
        ))
    }

    @Test
    fun actionWritesBeforeDismissalAndIgnoresDuplicateOrCorrectedMarks() {
        val calls = mutableListOf<String>()
        val save = { calls.add("save"); Unit }
        val dismiss = { calls.add("dismiss"); Unit }
        val confirm = { calls.add("confirm"); Unit }
        applyWorkoutSkip(null, save, dismiss, confirm)
        applyWorkoutSkip(true, save, dismiss, confirm)
        applyWorkoutSkip(false, save, dismiss, confirm)
        assertEquals(listOf("save", "dismiss", "confirm", "dismiss"), calls)
        calls.clear()
        val outcome = runCatching { applyWorkoutSkip(null, { error("disk full") }, dismiss, confirm) }
        assertEquals(true, outcome.isFailure)
        assertEquals(emptyList<String>(), calls)
    }

    private fun at(zone: String, day: Int, hour: Int, minute: Int) =
        Calendar.getInstance(TimeZone.getTimeZone(zone)).apply {
            clear()
            set(2026, Calendar.DECEMBER, day, hour, minute)
        }
}
