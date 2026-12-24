package com.clara.miautreino

import android.Manifest
import android.app.AlarmManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.BroadcastReceiver
import android.content.Context
import android.content.SharedPreferences
import android.content.Intent
import android.content.pm.PackageManager
import android.media.AudioAttributes
import android.net.Uri
import android.os.Build
import android.widget.Toast
import android.util.Log
import java.time.Instant
import java.time.LocalDate
import java.time.ZonedDateTime
import java.util.Calendar
import java.util.UUID
import org.json.JSONArray
import org.json.JSONObject
import kotlin.random.Random

class WorkoutReminderReceiver : BroadcastReceiver() {
    override fun onReceive(context: Context, intent: Intent) {
        if (WorkoutReminder.handleAttendanceAction(context, intent)) return
        when (intent.action) {
            AlarmManager.ACTION_SCHEDULE_EXACT_ALARM_PERMISSION_STATE_CHANGED -> RestAlarm.reschedulePending(context)
            Intent.ACTION_BOOT_COMPLETED, Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_TIME_CHANGED, Intent.ACTION_TIMEZONE_CHANGED ->
                RestAlarm.restoreAfterBootOrClockChange(context)
        }
        WorkoutReminder.reschedule(
            context,
            firedAt = intent.getLongExtra("deadline", 0),
            firedDay = intent.getStringExtra("workout_day"),
            firedExpiry = intent.getLongExtra("workout_day_end", 0),
        )
    }
}

internal object WorkoutReminder {
    private const val ACTION_REMINDER = "com.clara.miautreino.WORKOUT_REMINDER"
    private const val ACTION_SKIP = "com.clara.miautreino.SKIP_WORKOUT_DAY"
    private const val WORKOUT_DAY = "workout_day"
    private const val WORKOUT_DAY_END = "workout_day_end"
    private const val PLANS = "attendance_plans"
    private const val DECISION = "attendance_day_"
    private const val TAG_PREFIX = "workout-day:"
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
        val prefs = preferences(context)
        val previousMinute = time(context)
        val previousDays = WorkoutReminder.days(context)
        val changed = previousMinute != minuteOfDay ||
            (minuteOfDay != null && previousDays != days)
        val plans = JSONObject(prefs.getString(PLANS, "{}")!!)
        val now = ZonedDateTime.now()
        if (!prefs.contains(PLANS) && previousMinute != null) {
            revisePlan(plans, now, null, previousMinute, WorkoutReminder.days(context))
        }
        revisePlan(plans, now, previousMinute, minuteOfDay, days)
        val editor = prefs.edit().putString(PLANS, plans.toString())
        if (changed) editor.putString("action_epoch", UUID.randomUUID().toString())
        if (minuteOfDay != null) {
            check(editor.putInt(MINUTE_OF_DAY, minuteOfDay)
                .putStringSet("days", days.map { it.toString() }.toSet()).commit())
            if (changed) cancelDisplayedReminders(context)
            reschedule(context)
            return
        }
        // Keep attendance and the last phrase when disabling reminders.
        check(editor.remove(MINUTE_OF_DAY).remove("days").remove(DEADLINE)
            .remove(WORKOUT_DAY).commit())
        val alarm = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        val pending = PendingIntent.getBroadcast(
            context, NOTIFICATION_ID, reminderIntent(context),
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_NO_CREATE,
        )
        if (pending != null) {
            alarm.cancel(pending)
            pending.cancel()
        }
        cancelDisplayedReminders(context)
    }

    private fun cancelDisplayedReminders(context: Context) {
        val manager = context.getSystemService(NotificationManager::class.java)
        manager.cancel(NOTIFICATION_ID)
        manager.activeNotifications.filter { it.id == NOTIFICATION_ID && it.tag?.startsWith(TAG_PREFIX) == true }
            .forEach { manager.cancel(it.tag, it.id) }
    }

    private fun revisePlan(
        plans: JSONObject, now: ZonedDateTime, previous: Int?, minute: Int?, days: Set<Int>,
    ) {
        val keys = plans.keys().asSequence().toList()
        val existing = keys.filter { it <= now.toLocalDate().toString() }.maxOrNull()
            ?.let { plans.getJSONArray(it) }
        val existingDays = (0 until (existing?.length() ?: 0)).map { existing!!.getInt(it) }.toSet()
        val tomorrow = now.toLocalDate().plusDays(1).toString()
        val day = workoutPlanEffectiveDay(
            now, previous, minute, existingDays, days, plans.has(tomorrow),
        ).toString()
        keys.filter { it >= day }.forEach { plans.remove(it) }
        val current = keys.filter { it < day }.maxOrNull()?.let { plans.getJSONArray(it).toString() }
        val next = JSONArray(if (minute == null) emptyList() else days.sorted())
        // Keep the frozen-today marker even when only the time changed.
        if (day == tomorrow || current != next.toString()) plans.put(day, next)
    }

    private fun initializeAttendance(context: Context) {
        val prefs = preferences(context)
        val minute = time(context) ?: return
        if (prefs.contains(PLANS)) return
        val plans = JSONObject()
        revisePlan(plans, ZonedDateTime.now(), null, minute, days(context))
        check(prefs.edit().putString(PLANS, plans.toString()).commit())
    }

    fun attendance(context: Context): String {
        initializeAttendance(context)
        val prefs = preferences(context)
        val decisions = JSONObject()
        prefs.all.forEach { (key, value) ->
            if (key.startsWith(DECISION) && value is Boolean) {
                decisions.put(key.removePrefix(DECISION), value)
            }
        }
        return JSONObject()
            .put("plans", JSONObject(prefs.getString(PLANS, "{}")!!))
            .put("decisions", decisions).toString()
    }

    fun correctAttendance(context: Context, day: String) {
        val date = LocalDate.parse(day)
        require(date.toString() == day)
        saveDecision(preferences(context), day, false)
        if (date >= LocalDate.now()) refreshAfterDecision(context)
    }

    private fun decision(prefs: SharedPreferences, key: String): Boolean? =
        if (prefs.contains(key)) prefs.getBoolean(key, false) else null

    private fun saveDecision(prefs: SharedPreferences, day: String, absent: Boolean) {
        val key = DECISION + day
        val previous = decision(prefs, key)
        if (previous == absent) return
        if (!prefs.edit().putBoolean(key, absent).commit()) {
            val undo = prefs.edit()
            if (previous == null) undo.remove(key) else undo.putBoolean(key, previous)
            undo.commit()
            error("Falha ao salvar presença")
        }
    }

    private fun plannedOn(prefs: SharedPreferences, day: LocalDate): Boolean? {
        val plans = JSONObject(prefs.getString(PLANS, "{}")!!)
        val revision = plans.keys().asSequence()
            .filter { it <= day.toString() }.maxOrNull() ?: return null
        val days = plans.getJSONArray(revision)
        return (0 until days.length()).any { days.getInt(it) == day.dayOfWeek.value }
    }

    fun handleAttendanceAction(context: Context, intent: Intent): Boolean {
        if (intent.action != ACTION_SKIP) return false
        val day = intent.data?.lastPathSegment ?: return true
        val date = runCatching { LocalDate.parse(day) }.getOrNull() ?: return true
        if (date.toString() != day) return true
        val expiry = intent.getLongExtra(WORKOUT_DAY_END, 0)
        if (System.currentTimeMillis() >= expiry) return true
        val prefs = preferences(context)
        // A reset invalidates previously issued actions, including queued callbacks.
        val epoch = intent.getStringExtra("epoch") ?: return true
        if (prefs.getString("action_epoch", null) != epoch || plannedOn(prefs, date) == false) return true
        val manager = context.getSystemService(NotificationManager::class.java)
        try {
            applyWorkoutSkip(
                previous = decision(prefs, DECISION + day),
                save = { saveDecision(prefs, day, true) },
                dismiss = { manager.cancel(TAG_PREFIX + day, NOTIFICATION_ID) },
                confirm = {
                    if (prefs.getString(WORKOUT_DAY, null) == day) refreshAfterDecision(context)
                    Toast.makeText(context, "Falta registrada.", Toast.LENGTH_SHORT).show()
                },
            )
        } catch (_: Exception) {
            Toast.makeText(context, "Não foi possível salvar a falta. Tente novamente.", Toast.LENGTH_SHORT).show()
        }
        return true
    }

    private fun refreshAfterDecision(context: Context) {
        try {
            reschedule(context)
        } catch (error: Exception) {
            Log.w("WorkoutReminder", "Unable to refresh workout reminder", error)
        }
    }

    fun reset(context: Context) {
        configure(context, null)
        val prefs = preferences(context)
        val editor = prefs.edit().remove(PLANS).remove("action_epoch")
        prefs.all.keys.filter { it.startsWith(DECISION) }.forEach { editor.remove(it) }
        check(editor.commit())
    }

    fun ensureScheduled(context: Context) {
        initializeAttendance(context)
        val scheduled = preferences(context).getLong(DEADLINE, 0)
        val now = System.currentTimeMillis()
        if (scheduled > now || now - scheduled >= WORKOUT_REMINDER_HOUR) reschedule(context)
    }

    fun reschedule(context: Context, firedAt: Long = 0, firedDay: String? = null, firedExpiry: Long = 0) {
        val minuteOfDay = time(context) ?: return
        val preferences = preferences(context)
        if (firedAt != 0L && firedAt != preferences.getLong(DEADLINE, 0)) return
        val now = Calendar.getInstance()
        val zone = now.timeZone.toZoneId()
        val deadline = nextWorkoutReminderAt(now, minuteOfDay, days(context)) {
            preferences.getBoolean(DECISION + it.toString(), false)
        }
        val day = Instant.ofEpochMilli(deadline + WORKOUT_REMINDER_HOUR).atZone(zone).toLocalDate()
        val dayEnd = day.plusDays(1).atStartOfDay(zone).toInstant().toEpochMilli()
        val intent = reminderIntent(context).putExtra(DEADLINE, deadline)
            .putExtra(WORKOUT_DAY, day.toString()).putExtra(WORKOUT_DAY_END, dayEnd)
        val pending = PendingIntent.getBroadcast(
            context, NOTIFICATION_ID, intent,
            PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
        ) ?: return
        val manager = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
        preferences.edit().putLong(DEADLINE, deadline).putString(WORKOUT_DAY, day.toString()).apply()
        if (RestAlarm.canScheduleExactly(context)) {
            try {
                manager.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, deadline, pending)
            } catch (_: SecurityException) {
                manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, deadline, pending)
            }
        } else {
            manager.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, deadline, pending)
        }
        if (firedAt != 0L && now.timeInMillis - firedAt in 0L until WORKOUT_REMINDER_HOUR) {
            val target = firedDay ?: Instant.ofEpochMilli(firedAt + WORKOUT_REMINDER_HOUR)
                .atZone(zone).toLocalDate().toString()
            if (!preferences.getBoolean(DECISION + target, false)) {
                val expiry = if (firedExpiry != 0L) firedExpiry else
                    LocalDate.parse(target).plusDays(1).atStartOfDay(zone).toInstant().toEpochMilli()
                notify(context, target, expiry)
            }
        }
    }

    private fun notify(context: Context, day: String, expiry: Long) {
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
        val workoutDate = LocalDate.parse(day)
        val text = if (workoutDate != LocalDate.now()) {
            "$phrase\nTreino de ${workoutDate.dayOfMonth.toString().padStart(2, '0')}/${workoutDate.monthValue.toString().padStart(2, '0')}."
        } else phrase
        // Persist before delivery: a process restart cannot reuse the same phrase.
        prefs.edit().putString(LAST_PHRASE, phrase).putStringSet(USED_PHRASES, nextUsed).commit()
        val currentEpoch = prefs.getString("action_epoch", null)
        val epoch = currentEpoch ?: UUID.randomUUID().toString()
        if (decision(prefs, DECISION + day) != false &&
            (currentEpoch != null || prefs.edit().putString("action_epoch", epoch).commit())) {
            val action = Intent(context, WorkoutReminderReceiver::class.java)
                .setAction(ACTION_SKIP)
                .setData(Uri.Builder().scheme("miau-treino").authority("attendance").appendPath(epoch).appendPath(day).build())
                .putExtra(WORKOUT_DAY_END, expiry).putExtra("epoch", epoch)
            val skip = PendingIntent.getBroadcast(
                context, NOTIFICATION_ID, action, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT,
            )
            builder.addAction(Notification.Action.Builder(null, "Não vou hoje", skip).build())
        }
        manager.notify(
            TAG_PREFIX + day, NOTIFICATION_ID,
            builder.setSmallIcon(R.drawable.ic_notification)
                .setLargeIcon(MiauNotificationIcon.create(context))
                .setColor(0xFFD84678.toInt())
                .setContentTitle("Miau Treino")
                .setContentText(text)
                .setStyle(Notification.BigTextStyle().bigText(text))
                .setContentIntent(tap)
                .setAutoCancel(true)
                .setTimeoutAfter((expiry - System.currentTimeMillis()).coerceAtLeast(1))
                .setCategory(Notification.CATEGORY_REMINDER)
                .build(),
        )
    }

    private fun preferences(context: Context) =
        context.getSharedPreferences("miau_workout_reminder", Context.MODE_PRIVATE)

    private fun reminderIntent(context: Context) =
        Intent(context, WorkoutReminderReceiver::class.java).setAction(ACTION_REMINDER)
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
