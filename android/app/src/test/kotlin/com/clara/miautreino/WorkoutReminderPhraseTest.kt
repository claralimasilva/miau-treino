package com.clara.miautreino

import kotlin.random.Random
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class WorkoutReminderPhraseTest {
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
