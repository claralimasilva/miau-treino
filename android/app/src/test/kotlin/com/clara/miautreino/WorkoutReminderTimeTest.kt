package com.clara.miautreino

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

    private fun at(zone: String, day: Int, hour: Int, minute: Int) =
        Calendar.getInstance(TimeZone.getTimeZone(zone)).apply {
            clear()
            set(2026, Calendar.DECEMBER, day, hour, minute)
        }
}
