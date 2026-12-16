package com.clara.miautreino

import android.app.Activity
import android.content.Intent
import android.os.Build
import android.os.Handler
import android.os.Looper
import androidx.health.connect.client.HealthConnectClient
import androidx.health.connect.client.permission.HealthPermission
import androidx.health.connect.client.records.ExerciseSessionRecord
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.MethodChannel
import kotlinx.coroutines.runBlocking
import java.util.concurrent.Executors

internal class FitnessBridge(private val activity: Activity) {
    private val executor = Executors.newSingleThreadExecutor()
    private val handler = Handler(Looper.getMainLooper())
    private var channel: MethodChannel? = null
    private var pending: MethodChannel.Result? = null
    private var generation = 0

    fun bind(messenger: BinaryMessenger) {
        channel = MethodChannel(messenger, "com.clara.miautreino/fitness").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> query(result)
                    "readRecentSessions" -> readRecentSessions(result)
                    "requestExercisePermission" -> request(result)
                    "requestBackgroundPermission" -> result.error("fitness_background_paused", null, null)
                    "configureFitnessWork" -> {
                        val owner = call.argument<String>("owner")
                        val activated = call.argument<Number>("activated")?.toLong()
                        val expires = call.argument<Number>("expires")?.toLong()
                        if (owner == null || activated == null || expires == null) {
                            result.error("fitness_invalid_consent", null, null)
                        } else {
                            try {
                                FitnessWork.configure(activity, owner, activated, expires, false)
                                result.success(null)
                            } catch (_: Exception) {
                                result.error("fitness_work_failed", null, null)
                            }
                        }
                    }
                    "stopFitnessWork" -> {
                        try {
                            FitnessWork.stop(activity)
                            result.success(null)
                        } catch (_: Exception) {
                            result.error("fitness_work_failed", null, null)
                        }
                    }
                    "fitnessWorkStatus" -> {
                        try {
                            result.success(FitnessWork.status(activity))
                        } catch (_: Exception) {
                            result.error("fitness_work_failed", null, null)
                        }
                    }
                    "scanFitnessWork" -> scanWork(result)
                    "revokePermissions" -> {
                        if (pending != null) {
                            result.error("fitness_busy", null, null)
                        } else {
                            query(result, revoke = true)
                        }
                    }
                    "openSettings" -> {
                        try {
                            activity.startActivity(Intent(HealthConnectClient.ACTION_HEALTH_CONNECT_SETTINGS))
                            result.success(null)
                        } catch (_: Exception) {
                            result.error("fitness_settings_unavailable", null, null)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    private fun availability(): String {
        if (Build.VERSION.SDK_INT < 28) return "unsupported"
        return when (HealthConnectClient.getSdkStatus(activity)) {
            HealthConnectClient.SDK_AVAILABLE -> "available"
            HealthConnectClient.SDK_UNAVAILABLE_PROVIDER_UPDATE_REQUIRED -> "providerRequired"
            else -> "unsupported"
        }
    }

    private fun query(result: MethodChannel.Result, revoke: Boolean = false) {
        val currentGeneration = generation
        executor.execute {
            try {
                val status = availability()
                val response = if (status == "available") {
                    runBlocking {
                        val client = HealthConnectClient.getOrCreate(activity)
                        if (revoke) {
                            FitnessWork.stop(activity)
                            client.permissionController.revokeAllPermissions()
                        }
                        val granted = client.permissionController.getGrantedPermissions()
                        // Background processing is paused in the startup hotfix.
                        val backgroundAvailable = false
                        mapOf(
                            "availability" to status,
                            "exerciseGranted" to granted.contains(exercisePermission),
                            "backgroundAvailable" to backgroundAvailable,
                            "backgroundGranted" to (backgroundAvailable &&
                                granted.contains(HealthPermission.PERMISSION_READ_HEALTH_DATA_IN_BACKGROUND)),
                        )
                    }
                } else {
                    if (revoke) throw IllegalStateException("provider unavailable")
                    mapOf(
                        "availability" to status,
                        "exerciseGranted" to false,
                        "backgroundAvailable" to false,
                        "backgroundGranted" to false,
                    )
                }
                handler.post { if (generation == currentGeneration) result.success(response) }
            } catch (_: LinkageError) {
                handler.post {
                    if (generation == currentGeneration) result.error("fitness_access_failed", null, null)
                }
            } catch (_: Exception) {
                handler.post {
                    if (generation == currentGeneration) result.error("fitness_access_failed", null, null)
                }
            }
        }
    }

    private fun readRecentSessions(result: MethodChannel.Result) {
        if (pending != null) {
            result.error("fitness_busy", null, null)
            return
        }
        val currentGeneration = generation
        executor.execute {
            try {
                if (availability() != "available") throw SecurityException()
                val sessions = runBlocking {
                    FitnessSessionReader.read(HealthConnectClient.getOrCreate(activity))
                }
                handler.post {
                    if (generation == currentGeneration) result.success(sessions)
                }
            } catch (_: SecurityException) {
                handler.post {
                    if (generation == currentGeneration) result.error("fitness_permission_required", null, null)
                }
            } catch (_: LinkageError) {
                handler.post {
                    if (generation == currentGeneration) result.error("fitness_read_failed", null, null)
                }
            } catch (_: Exception) {
                handler.post {
                    if (generation == currentGeneration) result.error("fitness_read_failed", null, null)
                }
            }
        }
    }

    private fun scanWork(result: MethodChannel.Result) {
        val currentGeneration = generation
        executor.execute {
            try {
                runBlocking { FitnessWork.scan(activity, background = false) }
                handler.post {
                    if (generation == currentGeneration) result.success(FitnessWork.status(activity))
                }
            } catch (_: Exception) {
                handler.post {
                    if (generation == currentGeneration) result.error("fitness_work_failed", null, null)
                }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun request(result: MethodChannel.Result, background: Boolean = false) {
        if (pending != null) {
            result.error("fitness_busy", null, null)
            return
        }
        try {
            if (availability() != "available") {
                query(result)
                return
            }
            pending = result
            activity.startActivityForResult(
                Intent(activity, FitnessPermissionActivity::class.java)
                    .putExtra("background", background), REQUEST_EXERCISE,
            )
        } catch (_: Exception) {
            pending = null
            result.error("fitness_permission_failed", null, null)
        }
    }

    fun onActivityResult(requestCode: Int) {
        if (requestCode != REQUEST_EXERCISE) return
        val result = pending ?: return
        pending = null
        // The permission dialog's result is not the source of truth.
        query(result)
    }

    fun unbind() {
        generation++
        channel?.setMethodCallHandler(null)
        channel = null
        pending?.error("fitness_closed", null, null)
        pending = null
    }

    fun close() {
        unbind()
        executor.shutdownNow()
    }

    companion object {
        private const val REQUEST_EXERCISE = 8403
        val exercisePermission: String
            get() = HealthPermission.getReadPermission(ExerciseSessionRecord::class)
    }
}
