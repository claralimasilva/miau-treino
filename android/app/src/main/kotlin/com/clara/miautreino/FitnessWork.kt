package com.clara.miautreino

import android.content.Context
import android.os.Build
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.HealthConnectFeatures
import androidx.health.connect.client.permission.HealthPermission
import androidx.work.BackoffPolicy
import androidx.work.Constraints
import androidx.work.CoroutineWorker
import androidx.work.ExistingPeriodicWorkPolicy
import androidx.work.NetworkType
import androidx.work.PeriodicWorkRequestBuilder
import androidx.work.WorkManager
import androidx.work.WorkerParameters
import java.security.MessageDigest
import java.util.UUID
import java.util.concurrent.TimeUnit
import kotlinx.coroutines.CancellationException

// Local detection only. No credentials, raw exercise details or publication calls.
internal object FitnessWork {
    private const val PREFS = "miau_fitness_work"
    private const val WORK = "miau_fitness_scan"
    private val lock = Any()
    @Volatile private var foreground = false

    fun setForeground(value: Boolean) { foreground = value }

    internal data class Lease(
        val owner: String,
        val activated: Long,
        val expires: Long,
        val generation: String,
    )

    private fun prefs(context: Context) =
        context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)

    private fun lease(context: Context): Lease? {
        val p = prefs(context)
        val owner = p.getString("owner", null) ?: return null
        val generation = p.getString("generation", null) ?: return null
        val activated = p.getLong("activated", 0L)
        val expires = p.getLong("expires", 0L)
        val now = System.currentTimeMillis()
        if (activated <= 0 || activated > now || expires <= now) return null
        return Lease(owner, activated, expires, generation)
    }

    fun configure(context: Context, owner: String, activated: Long, expires: Long, background: Boolean) {
        val now = System.currentTimeMillis()
        require(owner.matches(Regex("^[0-9a-fA-F-]{36}$")))
        require(activated in 1..now && expires > now)
        synchronized(lock) {
            val p = prefs(context)
            val same = p.getString("owner", null) == owner && p.getLong("activated", 0L) == activated
            val edit = p.edit()
            if (!same) {
                edit.clear().putString("generation", UUID.randomUUID().toString())
            }
            check(edit.putString("owner", owner).putLong("activated", activated)
                .putLong("expires", minOf(expires, now + TimeUnit.HOURS.toMillis(24))).commit())
            if (!background) {
                WorkManager.getInstance(context).cancelUniqueWork(WORK)
                return
            }
            val request = PeriodicWorkRequestBuilder<FitnessScanWorker>(15, TimeUnit.MINUTES)
                .setConstraints(Constraints.Builder().setRequiredNetworkType(NetworkType.CONNECTED).build())
                .setBackoffCriteria(BackoffPolicy.EXPONENTIAL, 30, TimeUnit.SECONDS)
                .build()
            WorkManager.getInstance(context).enqueueUniquePeriodicWork(WORK, ExistingPeriodicWorkPolicy.KEEP, request)
        }
    }

    fun stop(context: Context) {
        synchronized(lock) {
            check(prefs(context).edit().clear().commit())
            WorkManager.getInstance(context).cancelUniqueWork(WORK)
        }
    }

    fun status(context: Context): Map<String, Any> = synchronized(lock) {
        val p = prefs(context)
        val active = lease(context) != null
        mapOf(
            "active" to active,
            "pending" to if (active) p.getStringSet("pending", emptySet())!!.size else 0,
            "lastScanMs" to if (active) p.getLong("lastScan", 0L) else 0L,
        )
    }

    private fun sameLease(context: Context, expected: Lease): Boolean =
        lease(context)?.generation == expected.generation

    private fun stopIfCurrent(context: Context, expected: Lease) {
        synchronized(lock) {
            if (sameLease(context, expected)) stop(context)
        }
    }

    private suspend fun hasAccess(client: HealthConnectClient, background: Boolean): Boolean {
        val granted = client.permissionController.getGrantedPermissions()
        if (!granted.contains(FitnessBridge.exercisePermission)) return false
        return !background || (
            client.features.getFeatureStatus(HealthConnectFeatures.FEATURE_READ_HEALTH_DATA_IN_BACKGROUND) ==
                HealthConnectFeatures.FEATURE_STATUS_AVAILABLE &&
                granted.contains(HealthPermission.PERMISSION_READ_HEALTH_DATA_IN_BACKGROUND)
            )
    }

    suspend fun scan(context: Context, background: Boolean) {
        val expected = synchronized(lock) { lease(context) } ?: return
        if (Build.VERSION.SDK_INT < 28 ||
            HealthConnectClient.getSdkStatus(context) != HealthConnectClient.SDK_AVAILABLE) {
            stopIfCurrent(context, expected)
            return
        }
        val client = HealthConnectClient.getOrCreate(context)
        if (!hasAccess(client, false)) {
            stopIfCurrent(context, expected)
            return
        }
        if (background && !hasAccess(client, true)) return
        if (!synchronized(lock) { sameLease(context, expected) }) return
        val records = FitnessSessionReader.read(client)
        if (!hasAccess(client, false)) {
            stopIfCurrent(context, expected)
            return
        }
        if (background && !hasAccess(client, true)) return
        val keys = records.mapNotNull { record ->
            val start = record["startMs"] as Long
            if (start < expected.activated) null else key(
                expected.owner, record["origin"] as String, record["id"] as String,
            )
        }.toSet()
        synchronized(lock) {
            if (!sameLease(context, expected)) return
            // Replace the snapshot: edited/deleted records do not create extra entries.
            // Delivery tombstones and cross-device idempotency belong to the server stage.
            val p = prefs(context)
            val confirmed = p.getStringSet("confirmed", emptySet()).orEmpty().intersect(keys)
            check(p.edit().putStringSet("pending", keys - confirmed)
                .putStringSet("confirmed", confirmed)
                .putLong("lastScan", System.currentTimeMillis()).commit())
        }
    }

    internal suspend fun backgroundLease(context: Context): Lease? {
        val expected = synchronized(lock) {
            if (foreground || prefs(context).getStringSet("pending", emptySet()).isNullOrEmpty()) null
            else lease(context)
        } ?: return null
        return if (canDeliver(context, expected)) expected else null
    }

    internal suspend fun canDeliver(context: Context, expected: Lease): Boolean {
        if (foreground || !synchronized(lock) { sameLease(context, expected) }) return false
        if (Build.VERSION.SDK_INT < 28 ||
            HealthConnectClient.getSdkStatus(context) != HealthConnectClient.SDK_AVAILABLE) return false
        return hasAccess(HealthConnectClient.getOrCreate(context), true) &&
            !foreground && synchronized(lock) { sameLease(context, expected) }
    }

    internal suspend fun backgroundRecords(context: Context, expected: Lease): List<Map<String, Any>> {
        if (!canDeliver(context, expected)) throw SecurityException()
        val records = FitnessSessionReader.read(HealthConnectClient.getOrCreate(context))
        if (!canDeliver(context, expected)) throw SecurityException()
        val pending = synchronized(lock) { prefs(context).getStringSet("pending", emptySet()).orEmpty().toSet() }
        return records.filter { record ->
            key(expected.owner, record["origin"] as String, record["id"] as String) in pending
        }
    }

    internal fun confirm(context: Context, owner: String, hash: String, expected: Lease? = null) {
        synchronized(lock) {
            val current = lease(context) ?: return
            if (current.owner != owner || (expected != null && current.generation != expected.generation)) return
            if (!hash.matches(Regex("^[0-9a-f]{64}$"))) return
            val p = prefs(context)
            val pending = p.getStringSet("pending", emptySet()).orEmpty()
            if (hash !in pending) return
            val confirmed = p.getStringSet("confirmed", emptySet()).orEmpty() + hash
            check(p.edit().putStringSet("pending", pending - hash)
                .putStringSet("confirmed", confirmed.take(256).toSet()).commit())
        }
    }

    internal fun key(owner: String, origin: String, id: String): String =
        MessageDigest.getInstance("SHA-256")
            .digest("$owner\u0000$origin\u0000$id".toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it.toInt() and 255) }
}

class FitnessScanWorker(context: Context, params: WorkerParameters) : CoroutineWorker(context, params) {
    override suspend fun doWork(): Result {
        return try {
            FitnessWork.scan(applicationContext, background = true)
            val lease = FitnessWork.backgroundLease(applicationContext)
            if (lease != null && !FitnessBackgroundRunner.deliver(applicationContext, lease)) {
                Result.retry()
            } else Result.success()
        } catch (cancelled: CancellationException) {
            throw cancelled
        } catch (_: SecurityException) {
            // Permission may have been revoked during the query; do not retry blindly.
            Result.success()
        } catch (_: Exception) {
            Result.retry()
        }
    }
}
