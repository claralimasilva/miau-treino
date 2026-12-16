package com.clara.miautreino

import java.time.Instant
import java.time.Duration
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class FitnessSessionReaderTest {
    private val now = Instant.parse("2026-12-16T12:00:00Z")
    private val from = now.minus(Duration.ofDays(7))
    private val start = now.minus(Duration.ofMinutes(30))

    @Test fun acceptsCompletedSamsungSession() {
        assertTrue(FitnessSessionReader.eligible(FitnessSessionReader.SAMSUNG_ORIGIN, 70, start, now, from, now))
    }

    @Test fun rejectsOtherOriginAndBreathing() {
        assertFalse(FitnessSessionReader.eligible("other.app", 70, start, now, from, now))
        assertFalse(FitnessSessionReader.eligible(FitnessSessionReader.SAMSUNG_ORIGIN, 33, start, now, from, now))
    }

    @Test fun rejectsShortFutureAndOutOfWindowSessions() {
        val origin = FitnessSessionReader.SAMSUNG_ORIGIN
        assertFalse(FitnessSessionReader.eligible(origin, 70, now.minusSeconds(59), now, from, now))
        assertFalse(FitnessSessionReader.eligible(origin, 70, start, now.plusSeconds(1), from, now))
        assertFalse(FitnessSessionReader.eligible(origin, 70, from.minusSeconds(1), now, from, now))
    }
}
