package com.clara.miautreino

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.media.RingtoneManager
import android.net.Uri
import android.os.Build
import org.json.JSONObject

class RestAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.data?.schemeSpecificPart ?: return
        RestAlarm.deliverFromReceiver(context, id)
    }
}

internal object RestAlarm {
    private const val LEGACY_CHANNEL_ID = "workout_rest"
    private const val CHANNEL_ID = "workout_rest_miau"
    private const val ALERT_CHANNEL_ID = "workout_rest_alert_v2"
    private const val ALERT_TIMEOUT_MS = 15_000L
    private const val NOTIFICATION_ID = 4101
    private const val PENDING_REST = "pending_rest"
    private const val PENDING_DEADLINE = "pending_deadline"

    fun canScheduleExactly(context: Context): Boolean =
        Build.VERSION.SDK_INT < Build.VERSION_CODES.S || alarmManager(context).canScheduleExactAlarms()

    fun schedule(context: Context, id: String, deadline: Long) {
        val preferences = preferences(context)
        preferences.getString(PENDING_REST, null)?.let { cancel(context, it) }

        val alarm = alarmManager(context)
        val pending = PendingIntent.getBroadcast(
            context,
            0,
            intent(context, id),
            PendingIntent.FLAG_IMMUTABLE,
        ) ?: return
        preferences.edit().putString(PENDING_REST, id).putLong(PENDING_DEADLINE, deadline).apply()
        if (canScheduleExactly(context)) {
            try {
                alarm.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, deadline, pending)
                return
            } catch (_: SecurityException) {
                // Access can be revoked between checking and scheduling.
            }
        }
        alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, deadline, pending)
    }

    // The exact-alarm grant can arrive while an inexact rest alarm is pending.
    fun reschedulePending(context: Context) {
        if (!canScheduleExactly(context)) return
        val preferences = preferences(context)
        val id = preferences.getString(PENDING_REST, null) ?: return
        val deadline = preferences.getLong(PENDING_DEADLINE, 0L)
        if (deadline > System.currentTimeMillis()) schedule(context, id, deadline)
    }

    // Restore only the existing pending token, never recreate a consumed
    // alarm from an old session (the receiver or Flutter may already have delivered it).
    fun restoreAfterBootOrClockChange(context: Context) {
        val preferences = preferences(context)
        val id = preferences.getString(PENDING_REST, null) ?: return
        val deadline = preferences.getLong(PENDING_DEADLINE, 0L)
        val flutter = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val session = runCatching {
            JSONObject(flutter.getString("flutter.miau_treino_active_session_v1", null) ?: "")
        }.getOrNull()
        if (flutter.contains("flutter.miau_treino_restore_journal_v1") ||
            !flutter.getBoolean("flutter.miau_notifications_enabled", false) ||
            session?.optString("restNotificationId") != id ||
            restDeadlineFromSession(session) != deadline) {
            cancel(context, id)
            return
        }
        val now = System.currentTimeMillis()
        if (deadline > now) schedule(context, id, deadline)
        else if (now - deadline <= 60_000L) deliver(context, id)
        else cancel(context, id)
    }

    fun cancel(context: Context, id: String) {
        consume(context, id)
    }

    fun clear(context: Context) {
        preferences(context).getString(PENDING_REST, null)?.let { cancel(context, it) }
        dismissNotice(context)
    }

    fun dismissNotice(context: Context) {
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.cancel(NOTIFICATION_ID)
    }

    fun deliverFromReceiver(context: Context, id: String) {
        val pending = preferences(context)
        if (pending.getString(PENDING_REST, null) != id) return
        val scheduled = pending.getLong(PENDING_DEADLINE, 0L)
        val flutter = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val session = runCatching {
            JSONObject(flutter.getString("flutter.miau_treino_active_session_v1", null) ?: "")
        }.getOrNull()
        // The app commits the session first. An old broadcast can race the
        // replacement schedule, or arrive after the app dies in that gap.
        if (session != null && session.optString("restNotificationId") == id &&
            !flutter.contains("flutter.miau_treino_restore_journal_v1")) {
            val saved = restDeadlineFromSession(session) ?: 0L
            if (saved > scheduled && saved > System.currentTimeMillis()) {
                schedule(context, id, saved)
                return
            }
        }
        deliver(context, id)
    }

    fun deliver(context: Context, id: String) {
        val pending = preferences(context)
        if (pending.getString(PENDING_REST, null) != id) return
        val deadline = pending.getLong(PENDING_DEADLINE, 0L)
        // Clock changes or a previously queued callback must not deliver early.
        if (deadline > System.currentTimeMillis()) {
            schedule(context, id, deadline)
            return
        }
        if (!consume(context, id)) return
        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                PackageManager.PERMISSION_GRANTED
        ) return

        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val sound = Uri.parse("android.resource://${context.packageName}/raw/miau_alerta")
        val channelId = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val legacy = manager.getNotificationChannel(LEGACY_CHANNEL_ID)
            val keepLegacy = legacy != null && (
                legacy.importance == NotificationManager.IMPORTANCE_NONE ||
                    legacy.sound == null ||
                    (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && legacy.hasUserSetSound())
                )
            val current = manager.getNotificationChannel(CHANNEL_ID)
            val existingAlert = manager.getNotificationChannel(ALERT_CHANNEL_ID)
            when {
                keepLegacy -> LEGACY_CHANNEL_ID
                existingAlert != null -> ALERT_CHANNEL_ID
                current == null -> ALERT_CHANNEL_ID
                WorkoutNotificationChannelPolicy.canUpgradeRest(
                    current.importance,
                    canInspectImportance = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q,
                    userSetImportance = Build.VERSION.SDK_INT >= Build.VERSION_CODES.Q && current.hasUserSetImportance(),
                    originalSound = current.sound == sound,
                    userSetSound = Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && current.hasUserSetSound(),
                ) -> ALERT_CHANNEL_ID
                else -> CHANNEL_ID
            }.also { selected ->
                if (selected == ALERT_CHANNEL_ID && existingAlert == null) {
                    manager.createNotificationChannel(
                        NotificationChannel(
                            ALERT_CHANNEL_ID,
                            "Descanso do treino",
                            NotificationManager.IMPORTANCE_HIGH,
                        ).apply {
                            description = "Aviso breve quando o descanso entre séries terminar."
                            setSound(current?.sound ?: sound, current?.audioAttributes ?: AudioAttributes.Builder()
                                .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                                .build())
                            if (current != null) {
                                setShowBadge(current.canShowBadge())
                                current.vibrationPattern?.let { vibrationPattern = it }
                                enableVibration(current.shouldVibrate())
                                val visibility = current.lockscreenVisibility
                                if (visibility in setOf(Notification.VISIBILITY_PUBLIC, Notification.VISIBILITY_PRIVATE, Notification.VISIBILITY_SECRET)) {
                                    lockscreenVisibility = visibility
                                }
                            } else {
                                enableVibration(true)
                            }
                        },
                    )
                }
            }
        } else {
            CHANNEL_ID
        }

        if (WorkoutNotificationVisibility.isVisible) {
            // The in-app timer already advances the exercise. Keep the sound,
            // but never post a system card while the app is on screen.
            if (manager.areNotificationsEnabled()) {
                val channel = manager.getNotificationChannel(channelId)
                val interruption = manager.currentInterruptionFilter
                val allowedByDnd = interruption == NotificationManager.INTERRUPTION_FILTER_ALL ||
                    (interruption == NotificationManager.INTERRUPTION_FILTER_PRIORITY &&
                        channel?.canBypassDnd() == true)
                if (channel != null && channel.importance >= NotificationManager.IMPORTANCE_DEFAULT &&
                    channel.sound != null && allowedByDnd) {
                    runCatching {
                        RingtoneManager.getRingtone(context.applicationContext, channel.sound)?.apply {
                            audioAttributes = channel.audioAttributes ?: AudioAttributes.Builder()
                                .setUsage(AudioAttributes.USAGE_NOTIFICATION).build()
                            play()
                        }
                    }
                }
            }
            return
        }

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).setSound(sound).setDefaults(Notification.DEFAULT_VIBRATE)
        }
        val openApp = Intent(context, MainActivity::class.java)
            .setAction(Intent.ACTION_MAIN)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val openAppOnTap = PendingIntent.getActivity(
            context,
            NOTIFICATION_ID,
            openApp,
            PendingIntent.FLAG_IMMUTABLE,
        )
        manager.notify(
            NOTIFICATION_ID,
            builder
                .setSmallIcon(R.drawable.ic_notification)
                .setLargeIcon(MiauNotificationIcon.create(context))
                .setColor(0xFFD84678.toInt())
                .setContentTitle("Descanso concluído")
                .setContentText("Hora de continuar o treino!")
                .setContentIntent(openAppOnTap)
                .setAutoCancel(true)
                .setOngoing(false)
                .setTimeoutAfter(ALERT_TIMEOUT_MS)
                .setCategory(Notification.CATEGORY_STATUS)
                .build(),
        )
    }

    // Both callbacks run on the main thread. Clearing the matching token first
    // lets only one deliver, including after the Flutter UI resumes.
    private fun consume(context: Context, id: String): Boolean {
        val preferences = preferences(context)
        if (preferences.getString(PENDING_REST, null) != id) return false
        preferences.edit().remove(PENDING_REST).remove(PENDING_DEADLINE).apply()
        val pending = PendingIntent.getBroadcast(
            context,
            0,
            intent(context, id),
            PendingIntent.FLAG_NO_CREATE or PendingIntent.FLAG_IMMUTABLE,
        )
        if (pending != null) {
            alarmManager(context).cancel(pending)
            pending.cancel()
        }
        return true
    }

    private fun alarmManager(context: Context) =
        context.getSystemService(Context.ALARM_SERVICE) as AlarmManager

    private fun preferences(context: Context) =
        context.getSharedPreferences("miau_rest_alarms", Context.MODE_PRIVATE)

    private fun intent(context: Context, id: String) = Intent(context, RestAlarmReceiver::class.java)
        .setData(Uri.fromParts("miau-treino-rest", id, null))
}
