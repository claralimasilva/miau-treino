package com.clara.miautreino

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.time.Instant
import java.time.ZoneId

class RestAlarmDeadlineTest {
    @Test fun persistedDeadlineIsStableAcrossTimezoneChanges() {
        val epoch = Instant.parse("2026-12-18T18:12:03.456Z").toEpochMilli()
        val session = JSONObject()
            .put("restDeadlineMs", epoch)
            .put("restEndsAt", "2026-12-18T15:12:03.456789")
        assertEquals(epoch, restDeadlineFromSession(session, ZoneId.of("Asia/Tokyo")))
        assertEquals(epoch, restDeadlineFromSession(session, ZoneId.of("America/Fortaleza")))
    }

    @Test fun previousInstallCanResumeLocalAndUtcRestDates() {
        val expected = Instant.parse("2026-12-18T18:12:03.456Z").toEpochMilli()
        val session = JSONObject().put("restEndsAt", "2026-12-18T15:12:03.456789")
        assertEquals(expected, restDeadlineFromSession(session, ZoneId.of("America/Fortaleza")))
        session.put("restEndsAt", "2026-12-18T18:12:03.456Z")
        assertEquals(expected, restDeadlineFromSession(session, ZoneId.of("Asia/Tokyo")))
    }

    @Test fun noOrInvalidDeadlineDoesNotRearm() {
        assertNull(restDeadlineFromSession(null))
        assertNull(restDeadlineFromSession(JSONObject()))
        assertNull(restDeadlineFromSession(JSONObject().put("restEndsAt", "not a time")))
        assertNull(restDeadlineFromSession(JSONObject().put("restDeadlineMs", -1)))
    }
}
