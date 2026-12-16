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
import android.graphics.drawable.Icon
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build

class RestAlarmReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        val id = intent.data?.schemeSpecificPart ?: return
        RestAlarm.deliver(context, id)
        WorkoutWidgetProvider.refresh(context)
    }
}

internal object RestAlarm {
    private const val LEGACY_CHANNEL_ID = "workout_rest"
    private const val CHANNEL_ID = "workout_rest_miau"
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

    fun cancel(context: Context, id: String) {
        consume(context, id)
    }

    fun clear(context: Context) {
        preferences(context).getString(PENDING_REST, null)?.let { cancel(context, it) }
        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        manager.cancel(NOTIFICATION_ID)
    }

    fun deliver(context: Context, id: String) {
        if (!consume(context, id)) return
        if (
            Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) !=
                PackageManager.PERMISSION_GRANTED
        ) return

        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val sound = Uri.parse("android.resource://${context.packageName}/raw/miau_alerta")
        val channelId = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val previous = manager.getNotificationChannel(LEGACY_CHANNEL_ID)
            val keepPrevious = previous != null && (
                previous.importance == NotificationManager.IMPORTANCE_NONE ||
                    previous.sound == null ||
                    (Build.VERSION.SDK_INT >= Build.VERSION_CODES.R && previous.hasUserSetSound())
                )
            if (keepPrevious) LEGACY_CHANNEL_ID else CHANNEL_ID
        } else {
            CHANNEL_ID
        }
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && channelId == CHANNEL_ID) {
            manager.createNotificationChannel(
                NotificationChannel(
                    CHANNEL_ID,
                    "Descanso do treino",
                    NotificationManager.IMPORTANCE_DEFAULT,
                ).apply {
                    description = "Avisos quando o descanso entre séries terminar."
                    setSound(sound, AudioAttributes.Builder()
                        .setUsage(AudioAttributes.USAGE_NOTIFICATION)
                        .build())
                    enableVibration(true)
                },
            )
        }

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(context, channelId)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).setSound(sound).setDefaults(Notification.DEFAULT_VIBRATE)
        }
        val openApp = Intent(context, MainActivity::class.java)
            .setAction(Intent.ACTION_MAIN)
            .addCategory(Intent.CATEGORY_LAUNCHER)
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
                .setLargeIcon(Icon.createWithResource(context, R.drawable.miau_launcher_art))
                .setColor(0xFFD84678.toInt())
                .setContentTitle("Descanso concluído")
                .setContentText("Hora de continuar o treino!")
                .setContentIntent(openAppOnTap)
                .setAutoCancel(true)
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
