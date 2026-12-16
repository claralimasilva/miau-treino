package com.clara.miautreino

import android.content.Context
import org.json.JSONArray
import org.json.JSONObject
import java.security.MessageDigest
import java.text.SimpleDateFormat
import java.util.Date
import java.util.Locale
import java.util.TimeZone
import java.util.UUID

/**
 * Native mutations are allowed only while Flutter has explicitly yielded its
 * session, or while no engine exists. All calls run on Android's main thread.
 * Every command is bound to the exact persisted revision rendered by the widget.
 */
internal object WidgetSessionCommands {
    private const val KEY = "flutter.miau_treino_active_session_v1"
    private const val JOURNAL = "flutter.miau_treino_restore_journal_v1"
    private val ownership = WidgetSessionOwnership()

    fun attach() = ownership.attach()
    fun detach() = ownership.detach()
    fun resume() = ownership.resume()
    fun pause() = ownership.pause()
    fun yieldSession(): Boolean = ownership.yieldSession()
    fun canWrite(): Boolean = ownership.canWrite()
    fun canWrite(context: Context): Boolean = canWrite() &&
        !context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE).contains(JOURNAL)

    fun revision(raw: String): String =
        MessageDigest.getInstance("SHA-256").digest(raw.toByteArray(Charsets.UTF_8))
            .joinToString("") { "%02x".format(it.toInt() and 255) }

    fun execute(context: Context, expected: String, action: String, exerciseId: String): WidgetCommandResult {
        if (!canWrite(context)) return WidgetCommandResult.BLOCKED
        val prefs = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        val raw = prefs.getString(KEY, null) ?: return WidgetCommandResult.STALE
        if (revision(raw) != expected) return WidgetCommandResult.STALE
        val result = runCatching { mutate(raw, action, exerciseId, System.currentTimeMillis()) }
            .getOrNull() ?: return WidgetCommandResult.STALE
        if (!prefs.edit().putString(KEY, result.first).commit()) return WidgetCommandResult.FAILED
        result.second?.let { token ->
            if (action == "expire" &&
                System.currentTimeMillis() - JSONObject(raw).getJSONObject("widget").optLong("deadline") <= 60_000L) {
                RestAlarm.deliver(context, token)
            } else RestAlarm.cancel(context, token)
        }
        if (action == "plus" || action == "minus") {
            val updated = JSONObject(result.first)
            val nextDeadline = updated.getJSONObject("widget").optLong("deadline")
            updated.optString("restNotificationId").takeIf { it.isNotBlank() }?.let {
                RestAlarm.schedule(context, it, nextDeadline)
            }
        }
        return WidgetCommandResult.APPLIED
    }

    /** Returns the new canonical session and an optional alarm token to cancel. */
    fun mutate(raw: String, action: String, exerciseId: String, now: Long): Pair<String, String?>? {
        val session = JSONObject(raw)
        if (session.optInt("version") != 1 || session.optString("id").isBlank()) return null
        val workout = session.getJSONObject("workout")
        val rows = workout.getJSONArray("exercises")
        val counts = session.getJSONArray("completed")
        val widget = session.getJSONObject("widget")
        val displayRows = widget.getJSONArray("rows")
        val size = rows.length()
        if (size == 0 || counts.length() != size || displayRows.length() != size) return null
        val ids = (0 until size).map { rows.getJSONObject(it).optString("id") }
        if (ids.any { it.isBlank() } || ids.toSet().size != size ||
            ids.indices.any { displayRows.getJSONObject(it).optString("id") != ids[it] }) return null
        if (widget.optString("workoutId") != workout.optString("id") ||
            widget.optInt("total", -1) != size) return null
        val current = session.getInt("exerciseIndex")
        if (current !in 0 until size || widget.optInt("index", -1) != current) return null
        fun count(i: Int): Int {
            val e = rows.getJSONObject(i)
            return if (e.optInt("durationSeconds") > 0) e.optInt("timedSets", 1) else e.optInt("sets", 3)
        }
        if ((0 until size).any { count(it) !in 1..1000 || counts.getInt(it) !in 0..count(it) }) return null
        fun pendingAfter(i: Int): Int? = (1..size).map { (i + it) % size }
            .firstOrNull { counts.getInt(it) < count(it) }
        val deadline = widget.optLong("deadline", 0)
        val hasRest = deadline > 0L
        var alarm: String? = null
        var index = current
        when (action) {
            "undo" -> {
                if (hasRest) return null
                val undo = session.optJSONObject("widgetUndo") ?: return null
                if (undo.optString("exerciseId") != exerciseId) return null
                val before = undo.getJSONObject("before")
                if (before.optString("id") != session.optString("id")) return null
                before.put("widgetRevision", UUID.randomUUID().toString())
                return before.toString() to null
            }
            "plus", "minus" -> {
                if (!hasRest || deadline <= now || rows.getJSONObject(current).optString("id") != exerciseId) return null
                val delta = if (action == "plus") 15000L else -15000L
                val adjusted = (deadline + delta).coerceIn(now + 1000L, now + 3600000L)
                alarm = session.optString("restNotificationId").takeIf { it.isNotBlank() }
                if (alarm != null) session.put("restNotificationId", UUID.randomUUID().toString())
                session.put("restEndsAt", iso(adjusted))
                widget.put("deadline", adjusted)
                session.remove("widgetUndo")
            }
            "skip", "expire" -> {
                if (!hasRest || rows.getJSONObject(current).optString("id") != exerciseId) return null
                if (action == "expire" && deadline > now) return null
                alarm = session.optString("restNotificationId").takeIf { it.isNotBlank() }
                if (counts.getInt(current) >= count(current)) index = pendingAfter(current) ?: current
                session.remove("widgetUndo")
                session.remove("restEndsAt")
                session.remove("restNotificationId")
                widget.remove("deadline")
                widget.remove("afterRest")
                widget.remove("afterRestIndex")
            }
            "done" -> {
                // Never mark an exercise during a rest, even an expired one;
                // first normalize that transition with the skip command.
                if (hasRest) return null
                val target = (0 until size).firstOrNull {
                    rows.getJSONObject(it).optString("id") == exerciseId
                } ?: return null
                val exercise = rows.getJSONObject(target)
                if (counts.getInt(target) >= count(target)) return null
                val previous = JSONObject(raw).apply { remove("widgetUndo") }
                val performed = session.optJSONArray("performedSets") ?: JSONArray()
                val updated = JSONArray()
                val timed = exercise.optInt("durationSeconds") > 0
                val prior = counts.getInt(target)
                for (i in 0 until performed.length()) {
                    val set = performed.getJSONObject(i)
                    if (set.optString("exerciseId") != exerciseId ||
                        set.optBoolean("timed") != timed || set.optInt("ordinal") <= prior) {
                        updated.put(set)
                    }
                }
                for (ordinal in prior + 1..count(target)) {
                    // As in the Flutter whole-exercise action, no invented metrics.
                    updated.put(JSONObject().put("exerciseId", exerciseId)
                        .put("name", exercise.getString("name"))
                        .put("focus", exercise.getString("focus"))
                        .put("ordinal", ordinal).put("timed", timed))
                }
                val beforeCheck = session.optJSONObject("beforeCheck") ?: JSONObject()
                beforeCheck.put(exerciseId, prior)
                session.put("beforeCheck", beforeCheck)
                session.optJSONObject("timedDeadlines")?.remove(exerciseId)
                counts.put(target, count(target))
                session.put("performedSets", updated)
                session.put("lastActivity", iso(now))
                session.put("widgetUndo", JSONObject().put("exerciseId", exerciseId).put("before", previous))
                index = if (target == current || counts.getInt(current) >= count(current)) {
                    pendingAfter(target) ?: target
                } else current
            }
            else -> return null
        }
        session.put("widgetRevision", UUID.randomUUID().toString())
        session.put("exerciseIndex", index)
        widget.put("index", index)
        widget.put("done", (0 until size).count { counts.getInt(it) >= count(it) })
        for (i in 0 until size) {
            displayRows.getJSONObject(i)
                .put("done", counts.getInt(i) >= count(i))
                .put("completedSets", counts.getInt(i))
                .put("totalSets", count(i))
        }
        return session.toString() to alarm
    }

    private fun iso(now: Long): String =
        SimpleDateFormat("yyyy-MM-dd'T'HH:mm:ss.SSS'Z'", Locale.ROOT).apply {
            timeZone = TimeZone.getTimeZone("UTC")
        }.format(Date(now))
}
