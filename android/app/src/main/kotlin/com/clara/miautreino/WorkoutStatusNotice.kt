package com.clara.miautreino

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.text.format.DateUtils
import java.util.UUID

/** Uses Android's own clock; does not schedule periodic app work. */
internal class WorkoutStatusNotice(private val context: Context) {
    private val manager get() = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    private var nonce: String? = null
    private var setKey = ""
    private var restDeadline = 0L
    private val restHandler = Handler(Looper.getMainLooper())
    private var restEndTask: Runnable? = null
    private data class Snapshot(
        val started: Long, val rest: Long, val nextSet: String,
        val workoutName: String, val exerciseName: String, val canSkipRest: Boolean,
        val onRestEnd: (Long) -> Unit,
    )
    private var snapshot: Snapshot? = null

    /** Keep the latest status while visible; only post it once the app leaves the screen. */
    fun onVisibilityChanged(visible: Boolean) {
        if (visible) {
            restEndTask?.let { restHandler.removeCallbacks(it) }
            restEndTask = null
            // Do not invalidate the click nonce here: a finish action may have
            // launched this Activity just before onStart/onNewIntent.
            manager.cancel(TAG, ID)
        } else {
            snapshot?.let(::post)
        }
    }

    /** Importance is immutable on an existing channel; keep the old channel's
     * opt-out and quiet preferences when creating the replacement. */
    private fun ensureProgressChannel() {
        if (manager.getNotificationChannel(CHANNEL) != null) return
        val previous = manager.getNotificationChannel(LEGACY_CHANNEL)
        val importance = WorkoutNotificationChannelPolicy.progressImportance(previous?.importance)
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, "Treino em andamento", importance).apply {
                description = "Contador do treino e descanso na gaveta, sem alertas."
                setSound(null, null)
                enableVibration(false)
                if (previous != null) {
                    setShowBadge(previous.canShowBadge())
                    val visibility = previous.lockscreenVisibility
                    if (visibility in setOf(Notification.VISIBILITY_PUBLIC, Notification.VISIBILITY_PRIVATE, Notification.VISIBILITY_SECRET)) {
                        lockscreenVisibility = visibility
                    }
                }
            },
        )
    }

    fun openSettings() {
        ensureProgressChannel()
        val appIntent = Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
            .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
        val intent = if (manager.areNotificationsEnabled()) {
            Intent(Settings.ACTION_CHANNEL_NOTIFICATION_SETTINGS)
                .putExtra(Settings.EXTRA_APP_PACKAGE, context.packageName)
                .putExtra(Settings.EXTRA_CHANNEL_ID, CHANNEL)
        } else {
            appIntent
        }
        try {
            context.startActivity(intent)
        } catch (_: android.content.ActivityNotFoundException) {
            context.startActivity(appIntent)
        }
    }

    fun show(
        started: Long,
        rest: Long,
        nextSet: String,
        workoutName: String,
        exerciseName: String,
        canSkipRest: Boolean,
        onRestEnd: (Long) -> Unit,
    ): Boolean {
        if (started <= 0L) {
            cancel()
            return false
        }
        val next = Snapshot(started, rest, nextSet, workoutName, exerciseName, canSkipRest, onRestEnd)
        snapshot = next
        if (WorkoutNotificationVisibility.isVisible) {
            manager.cancel(TAG, ID)
            return true // Snapshot accepted; intentionally no notification.
        }
        return post(next)
    }

    private fun post(status: Snapshot): Boolean {
        restEndTask?.let { restHandler.removeCallbacks(it) }
        restEndTask = null
        if (WorkoutNotificationVisibility.isVisible) return true
        val (started, rest, nextSet, workoutName, exerciseName, canSkipRest, onRestEnd) = status
        if (started <= 0L || (Build.VERSION.SDK_INT >= 33 &&
                context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
        ) return false
        if (!manager.areNotificationsEnabled()) return false
        ensureProgressChannel()
        // Replace only the stale ongoing card from the immutable old channel.
        if (manager.activeNotifications.any { it.tag == TAG && it.id == ID &&
                it.notification.channelId == LEGACY_CHANNEL }) manager.cancel(TAG, ID)
        if (manager.getNotificationChannel(CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE) return false
        val now = System.currentTimeMillis()
        if (rest > 0L && rest <= now) {
            // Let Flutter advance an elapsed rest before showing the next state.
            onRestEnd(rest)
            return true
        }
        val resting = rest > now
        val elapsed = DateUtils.formatElapsedTime((now - started).coerceAtLeast(0L) / 1000L)
        val key = UUID.randomUUID().toString()
        nonce = key
        setKey = nextSet
        restDeadline = if (resting) rest else 0L
        val workout = workoutName.trim().take(80).ifBlank { "Treino em andamento" }
        val exercise = exerciseName.trim().take(80)
        fun link(code: Int, action: String, opensApp: Boolean = false): PendingIntent {
            val pending = Intent(INTENT_PREFIX + action)
                .setData(Uri.parse("miau-treino://workout-notification/$key/$action"))
                .putExtra("workout_action_nonce", key)
            val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
            return if (opensApp) {
                pending.setClass(context, MainActivity::class.java)
                    .setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                PendingIntent.getActivity(context, code, pending, flags)
            } else {
                pending.setPackage(context.packageName)
                PendingIntent.getBroadcast(context, code, pending, flags)
            }
        }
        val notice = Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(if (resting) "Descanso restante · $workout" else workout)
            // The system chronometer keeps the actual remaining time live
            // in the header; don't duplicate a stale countdown in the body.
            .setSubText(if (resting) "Restante" else null)
            .setContentText(
                if (resting) listOf(exercise, "Tempo de treino: $elapsed").filter { it.isNotBlank() }.joinToString(" · ")
                else exercise.ifBlank { "Tempo de treino" },
            )
            .setWhen(if (resting) rest else started)
            .setUsesChronometer(true)
            .setChronometerCountDown(resting)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setContentIntent(link(8410, "open", opensApp = true))
        if (resting) {
            // Keep the same card while Flutter advances the active session.
            // A fallback expiry removes a stale card if the engine was stopped.
            notice.setTimeoutAfter(rest - now + 5000L)
            if (canSkipRest) {
                notice.addAction(Notification.Action.Builder(null, "Pular descanso", link(8413, "skip")).build())
            }
        }
        if (nextSet.isNotEmpty() && !resting) {
            notice.addAction(Notification.Action.Builder(null, "Concluir série", link(8411, "set")).build())
        }
        notice.addAction(Notification.Action.Builder(null, "Encerrar treino", link(8412, "finish", opensApp = true)).build())
        return try {
            manager.notify(TAG, ID, notice.build())
            if (resting) {
                val task = Runnable {
                    restEndTask = null
                    if (nonce == key && restDeadline == rest) onRestEnd(rest)
                }
                restEndTask = task
                restHandler.postDelayed(task, rest - now + 30L)
            }
            true
        } catch (_: SecurityException) {
            // Permission can change while the activity is backgrounded.
            nonce = null
            false
        }
    }

    fun consume(intent: Intent, fromBroadcast: Boolean = false): String? {
        if (nonce == null || intent.getStringExtra("workout_action_nonce") != nonce) return null
        val command = when (intent.action) {
            SERIES_ACTION -> if (fromBroadcast) setKey.ifEmpty { return null } else return null
            INTENT_PREFIX + "finish" -> if (fromBroadcast) return null else "finish"
            INTENT_PREFIX + "open" -> if (fromBroadcast) return null else "open"
            SKIP_ACTION -> {
                if (!fromBroadcast || restDeadline <= System.currentTimeMillis()) return null
                "rest:$restDeadline"
            }
            else -> return null
        }
        nonce = null
        return command
    }

    fun cancel() {
        snapshot = null
        restEndTask?.let { restHandler.removeCallbacks(it) }
        restEndTask = null
        nonce = null
        setKey = ""
        restDeadline = 0L
        manager.cancel(TAG, ID)
    }

    companion object {
        private const val LEGACY_CHANNEL = "workout_progress"
        private const val CHANNEL = "workout_progress_quiet_v2"
        private const val TAG = "miau.workout.progress"
        private const val ID = 8410
        private const val INTENT_PREFIX = "com.clara.miautreino.WORKOUT_"
        const val SERIES_ACTION = INTENT_PREFIX + "set"
        const val SKIP_ACTION = INTENT_PREFIX + "skip"
    }
}
