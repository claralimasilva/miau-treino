package com.clara.miautreino

import org.json.JSONObject
import java.time.Instant
import java.time.LocalDateTime
import java.time.ZoneId

/** A plain session deadline; older snapshots already carry the ISO session date. */
internal fun restDeadlineFromSession(
    session: JSONObject?,
    zone: ZoneId = ZoneId.systemDefault(),
): Long? {
    if (session == null) return null
    val epoch = session.optLong("restDeadlineMs", 0L)
    if (epoch > 0L) return epoch
    val saved = session.optString("restEndsAt")
    if (saved.isBlank()) return null
    val instant = runCatching { Instant.parse(saved) }.getOrNull()
        ?: runCatching { LocalDateTime.parse(saved).atZone(zone).toInstant() }.getOrNull()
    return instant?.toEpochMilli()?.takeIf { it > 0L }
}
