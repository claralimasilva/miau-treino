package com.clara.miautreino

import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.records.ExerciseSessionRecord
import androidx.health.connect.client.records.metadata.DataOrigin
import androidx.health.connect.client.request.ReadRecordsRequest
import androidx.health.connect.client.time.TimeRangeFilter
import java.time.Duration
import java.time.Instant

internal object FitnessSessionReader {
    const val SAMSUNG_ORIGIN = "com.sec.android.app.shealth"
    private const val MAX_PAGES = 20

    suspend fun read(client: HealthConnectClient): List<Map<String, Any>> {
        suspend fun requirePermission() {
            if (!client.permissionController.getGrantedPermissions().contains(FitnessBridge.exercisePermission)) {
                throw SecurityException("exercise permission missing")
            }
        }
        requirePermission()
        val now = Instant.now()
        val from = now.minus(Duration.ofDays(7))
        val records = mutableMapOf<String, Map<String, Any>>()
        val seenTokens = mutableSetOf<String>()
        var token: String? = null
        var pages = 0
        do {
            if (++pages > MAX_PAGES) throw IllegalStateException("fitness page limit")
            requirePermission()
            val response = client.readRecords(
                ReadRecordsRequest(
                    recordType = ExerciseSessionRecord::class,
                    timeRangeFilter = TimeRangeFilter.between(from, now),
                    dataOriginFilter = setOf(DataOrigin(SAMSUNG_ORIGIN)),
                    ascendingOrder = false,
                    pageSize = 100,
                    pageToken = token,
                ),
            )
            for (record in response.records) {
                val id = record.metadata.id
                val origin = record.metadata.dataOrigin.packageName
                if (id.isBlank() || !eligible(origin, record.exerciseType, record.startTime, record.endTime, from, now)) continue
                records[id] = mapOf(
                    "id" to id,
                    "origin" to origin,
                    "exerciseType" to record.exerciseType,
                    "startMs" to record.startTime.toEpochMilli(),
                    "endMs" to record.endTime.toEpochMilli(),
                )
            }
            token = response.pageToken?.takeIf { it.isNotEmpty() }
            if (token != null && !seenTokens.add(token)) throw IllegalStateException("fitness repeated page")
        } while (token != null)
        requirePermission()
        return records.values.sortedByDescending { it["endMs"] as Long }
    }

    internal fun eligible(
        origin: String,
        exerciseType: Int,
        start: Instant,
        end: Instant,
        from: Instant,
        now: Instant,
    ): Boolean = origin == SAMSUNG_ORIGIN &&
        exerciseType >= 0 &&
        exerciseType != ExerciseSessionRecord.EXERCISE_TYPE_GUIDED_BREATHING &&
        !start.isBefore(from) && !end.isAfter(now) &&
        end.isAfter(start) && Duration.between(start, end).seconds >= 60
}
