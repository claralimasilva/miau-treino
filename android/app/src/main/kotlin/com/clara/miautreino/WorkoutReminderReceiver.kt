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
import android.net.Uri
import android.os.Build
import java.util.Calendar
import kotlin.random.Random

class WorkoutReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        when (intent.action) {
            AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED -> RestAlarm.reschedulePending(context)
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED ->
                RestAlarm.restoreAfterBootOrClockChange(context)
        }
        WorkoutReminder.reschedule(context, firedAt = intent.getLongExtra("deadline", 0))
    }
}

internal object WorkoutReminder {
    private const val ACTION_REMINDER = "com.clara.miautreino.WORKOUT_REMINDER"
    private const val CHANNEL_ID = "habitual_workout"
    private const val NOTIFICATION_ID = 4102
    private const val MINUTE_OF_DAY = "minute_of_day"
    private const val DEADLINE = "deadline"
    private const val LAST_PHRASE = "last_workout_phrase"
    private const val USED_PHRASES = "used_workout_phrases_v2"

    fun time(context: Context): Int? =
        preferences(context).getInt(MINUTE_OF_DAY, -1).takeIf { it in 0..1439 }

    fun days(context: Context): Set<Int> =
        preferences(context).getStringSet("days", null)
            ?.mapNotNull { it.toIntOrNull()?.takeIf { day -> day in 1..7 } }
            ?.toSet()?.takeIf { it.isNotEmpty() } ?: (1..7).toSet()

    fun configure(context: Context, minuteOfDay: Int?, days: Set<Int> = days(context)) {
        val preferences = preferences(context)
        if (minuteOfDay == null) {
            // Keep the last phrase when temporarily disabling the reminder.
            preferences.edit().remove(MINUTE_OF_DAY).remove("days").remove(DEADLINE).apply()
            val alarm = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val pending = PendingIntent.getBroadcast(
                context, NOTIFICATION_ID, reminderIntent(context),
                PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE,
            )
            if (pending != null) {
                alarm.cancel(pending)
                pending.cancel()
            }
            (context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager).cancel(NOTIFICATION_ID)
            return
        }
        preferences.edit().putInt(MINUTE_OF_DAY, minuteOfDay)
            .putStringSet("days", days.map { it.toString() }.toSet()).apply()
        reschedule(context)
    }

    fun ensureScheduled(context: Context) {
        val scheduled = preferences(context).getLong(DEADLINE, 0)
        val now = System.currentTimeMillis()
        if (scheduled > now || now - scheduled >= HOUR_MILLIS) reschedule(context)
    }

    fun reschedule(context: Context, firedAt: Long = 0) {
        val minuteOfDay = time(context) ?: return
        val preferences = preferences(context)
        if (firedAt != 0L && firedAt != preferences.getLong(DEADLINE, 0)) return
        val now = Calendar.getInstance()
        val deadline = nextWorkoutReminderAt(now, minuteOfDay, days(context))
        val intent = reminderIntent(context).putExtra(DEADLINE, deadline)
        val pending = PendingIntent.getBroadcast(
            context, NOTIFICATION_ID, intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        ) ?: return
        val manager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        preferences.edit().putLong(DEADLINE, deadline).apply()
        if (RestAlarm.canScheduleExactly(context)) {
            try {
                manager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, deadline, pending)
            } catch (_: SecurityException) {
                manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, deadline, pending)
            }
        } else {
            manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, deadline, pending)
        }
        if (firedAt != 0L && now.timeInMillis - firedAt in 0L until HOUR_MILLIS) notify(context)
    }

    private fun notify(context: Context) {
        if (Build.VERSION.SDK_INT >= 33 &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return

        val manager = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        val sound = Uri.parse("android.resource://${context.packageName}/raw/miau_alerta")
        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            manager.createNotificationChannel(
                NotificationChannel(CHANNEL_ID, "Horário de treino", NotificationManager.IMPORTANCE_DEFAULT).apply {
                    setSound(sound, AudioAttributes.Builder().setUsage(AudioAttributes.USAGE_NOTIFICATION).build())
                    enableVibration(true)
                },
            )
            Notification.Builder(context, CHANNEL_ID)
        } else {
            @Suppress("DEPRECATION")
            Notification.Builder(context).setSound(sound).setDefaults(Notification.DEFAULT_VIBRATE)
        }
        val openApp = Intent(context, MainActivity::class.java)
            .setAction(Intent.ACTION_MAIN)
            .addCategory(Intent.CATEGORY_LAUNCHER)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val tap = PendingIntent.getActivity(context, NOTIFICATION_ID, openApp, PendingIntent.FLAG_IMMUTABLE)
        val prefs = preferences(context)
        val previous = prefs.getString(LAST_PHRASE, null)
        val used = prefs.getStringSet(USED_PHRASES, null) ?: setOfNotNull(previous)
        val (phrase, nextUsed) = rotateWorkoutPhrase(previous, used)
        // Persist before delivery: a process restart cannot reuse the same phrase.
        prefs.edit().putString(LAST_PHRASE, phrase).putStringSet(USED_PHRASES, nextUsed).commit()
        manager.notify(
            NOTIFICATION_ID,
            builder.setSmallIcon(R.drawable.ic_notification)
                .setLargeIcon(MiauNotificationIcon.create(context))
                .setColor(0xFFD84678.toInt())
                .setContentTitle("Miau Treino")
                .setContentText(phrase)
                .setStyle(Notification.BigTextStyle().bigText(phrase))
                .setContentIntent(tap)
                .setAutoCancel(true)
                .setCategory(Notification.CATEGORY_REMINDER)
                .build(),
        )
    }

    private fun preferences(context: Context) =
        context.getSharedPreferences("miau_workout_reminder", Context.MODE_PRIVATE)

    private fun reminderIntent(context: Context) =
        Intent(context, WorkoutReminderReceiver::class.java).setAction(ACTION_REMINDER)
}

private const val HOUR_MILLIS = 3_600_000L

internal fun nextWorkoutReminderAt(now: Calendar, minuteOfDay: Int, days: Set<Int> = (1..7).toSet()): Long {
    require(days.isNotEmpty() && days.all { it in 1..7 })
    val workout = (now.clone() as Calendar).apply {
        set(Calendar.HOUR_OF_DAY, minuteOfDay / 60)
        set(Calendar.MINUTE, minuteOfDay % 60)
        set(Calendar.SECOND, 0)
        set(Calendar.MILLISECOND, 0)
    }
    while (workout.timeInMillis - HOUR_MILLIS <= now.timeInMillis ||
        ((workout.get(Calendar.DAY_OF_WEEK) + 5) % 7 + 1) !in days) {
        workout.add(Calendar.DAY_OF_YEAR, 1)
        // Normalize again after crossing a daylight-saving boundary.
        workout.set(Calendar.HOUR_OF_DAY, minuteOfDay / 60)
        workout.set(Calendar.MINUTE, minuteOfDay % 60)
    }
    return workout.timeInMillis - HOUR_MILLIS
}

internal val workoutReminderPhrases = listOf(
    "Miau! Seu treino começa em 1 hora!",
    "Uma hora para o treino! Separe sua água e bora mexer as patinhas.",
    "Miau, é quase hora de treinar! Falta só uma horinha.",
    "Prepare a garrafinha: seu momento de treino chega em 1 hora.",
    "Seu gatinho está na torcida! Daqui a 1 hora é hora de treinar.",
    "Uma patinha de cada vez: seu treino começa em 1 hora.",
    "Miau! Em 1 hora, reserve um tempinho para cuidar de você.",
    "Alongue as patinhas e se prepare: falta 1 hora para o treino!",
    "Daqui a 1 hora é hora de movimento. Miau, você consegue!",
    "Treino chegando em 1 hora! Seu gatinho já está de olho no relógio.",
)

internal fun nextWorkoutPhrase(previous: String?, random: Random = Random.Default): String =
    workoutReminderPhrases.filterNot { it == previous }.random(random)

internal data class WorkoutPhraseRotation(val phrase: String, val used: Set<String>)

internal fun rotateWorkoutPhrase(
    previous: String?,
    used: Set<String>,
    random: Random = Random.Default,
): WorkoutPhraseRotation {
    val known = used.intersect(workoutReminderPhrases.toSet())
    val remaining = workoutReminderPhrases.filterNot { it in known || it == previous }
    val cycle = if (remaining.isEmpty()) emptySet() else known
    val phrase = (remaining.ifEmpty { workoutReminderPhrases.filterNot { it == previous } }).random(random)
    return WorkoutPhraseRotation(phrase, cycle + phrase)
}
