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
import android.provider.Settings
import android.text.format.DateUtils
import java.util.UUID

/** Uses Android's own clock; does not schedule periodic app work. */
internal class WorkoutStatusNotice(private val context: Context) {
    private val manager get() = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
    private var nonce: String? = null
    private var setKey = ""
    private var restDeadline = 0L

    fun openSettings() {
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, "Treino em andamento", NotificationManager.IMPORTANCE_LOW),
        )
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

    fun show(started: Long, rest: Long, nextSet: String): Boolean {
        if (started <= 0L || (Build.VERSION.SDK_INT >= 33 &&
                context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED)
        ) return false
        if (!manager.areNotificationsEnabled()) return false
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, "Treino em andamento", NotificationManager.IMPORTANCE_LOW),
        )
        if (manager.getNotificationChannel(CHANNEL)?.importance == NotificationManager.IMPORTANCE_NONE) return false
        val now = System.currentTimeMillis()
        val resting = rest > now
        val elapsed = DateUtils.formatElapsedTime((now - started).coerceAtLeast(0L) / 1000L)
        val key = UUID.randomUUID().toString()
        nonce = key
        setKey = nextSet
        restDeadline = if (resting) rest else 0L
        fun link(code: Int, action: String) = PendingIntent.getActivity(
            context,
            code,
            Intent(context, MainActivity::class.java)
                .setAction(INTENT_PREFIX + action)
                .setData(Uri.parse("miau-treino://workout-notification/$key/$action"))
                .setFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP or Intent.FLAG_ACTIVITY_CLEAR_TOP)
                .putExtra("workout_action_nonce", key),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        )
        val notice = Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(if (resting) "Descanso" else "Treino em andamento")
            .setContentText(if (resting) "Tempo de treino: $elapsed" else "Tempo de treino")
            .setWhen(if (resting) rest else started)
            .setUsesChronometer(true)
            .setChronometerCountDown(resting)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setShowWhen(true)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setContentIntent(link(8410, "open"))
        if (resting) {
            notice.setTimeoutAfter(rest - now)
            notice.addAction(Notification.Action.Builder(null, "Pular descanso", link(8413, "skip")).build())
        }
        if (nextSet.isNotEmpty() && !resting) {
            notice.addAction(Notification.Action.Builder(null, "Concluir série", link(8411, "set")).build())
        }
        notice.addAction(Notification.Action.Builder(null, "Encerrar treino", link(8412, "finish")).build())
        return try {
            manager.notify(TAG, ID, notice.build())
            true
        } catch (_: SecurityException) {
            // Permission can change while the activity is backgrounded.
            nonce = null
            false
        }
    }

    fun consume(intent: Intent): String? {
        if (nonce == null || intent.getStringExtra("workout_action_nonce") != nonce) return null
        val command = when (intent.action) {
            INTENT_PREFIX + "set" -> setKey.ifEmpty { return null }
            INTENT_PREFIX + "finish" -> "finish"
            INTENT_PREFIX + "skip" -> {
                if (restDeadline <= System.currentTimeMillis()) return null
                "rest:$restDeadline"
            }
            else -> return null
        }
        nonce = null
        return command
    }

    fun cancel() {
        nonce = null
        setKey = ""
        restDeadline = 0L
        manager.cancel(TAG, ID)
    }

    private companion object {
        const val CHANNEL = "workout_progress"
        const val TAG = "miau.workout.progress"
        const val ID = 8410
        const val INTENT_PREFIX = "com.clara.miautreino.WORKOUT_"
    }
}
