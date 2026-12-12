package com.clara.miautreino

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews
import java.time.LocalDateTime
import java.time.OffsetDateTime
import java.time.ZoneId
import org.json.JSONException
import org.json.JSONObject

class WorkoutWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        update(context, manager, ids)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            Intent.ACTION_DATE_CHANGED, Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED, Intent.ACTION_MY_PACKAGE_REPLACED -> refresh(context)
        }
    }

    companion object {
        const val OPEN_TODAY = "com.clara.miautreino.OPEN_TODAY"

        fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, WorkoutWidgetProvider::class.java))
            update(context, manager, ids)
        }

        private fun update(context: Context, manager: AppWidgetManager, ids: IntArray) {
            if (ids.isEmpty()) return
            val name = workoutName(context)
            val openApp = Intent(context, MainActivity::class.java)
                .setAction(OPEN_TODAY)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            val pending = PendingIntent.getActivity(context, 6100, openApp, PendingIntent.FLAG_IMMUTABLE)
            val views = RemoteViews(context.packageName, R.layout.workout_widget).apply {
                setTextViewText(R.id.widget_workout_name, name ?: context.getString(R.string.widget_empty))
                setOnClickPendingIntent(R.id.workout_widget, pending)
            }
            manager.updateAppWidget(ids, views)
        }

        private fun workoutName(context: Context): String? {
            val saved = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
                .getString("flutter.miau_treino_data_v1", null)
                ?: return context.getString(R.string.widget_starter_workout)
            return try {
                val data = JSONObject(saved)
                val workouts = data.getJSONArray("workouts")
                if (workouts.length() == 0) return null
                val history = data.optJSONArray("history")
                var latest: JSONObject? = null
                var latestTime = Long.MIN_VALUE
                for (i in 0 until (history?.length() ?: 0)) {
                    val record = history?.optJSONObject(i) ?: continue
                    val date = record.optString("date")
                    val time = try {
                        OffsetDateTime.parse(date).toInstant().toEpochMilli()
                    } catch (_: Exception) {
                        try {
                            LocalDateTime.parse(date).atZone(ZoneId.systemDefault()).toInstant().toEpochMilli()
                        } catch (_: Exception) {
                            Long.MIN_VALUE
                        }
                    }
                    if (latest == null || time > latestTime) {
                        latest = record
                        latestTime = time
                    }
                }
                var index = -1
                if (latest != null) {
                    val id = latest.optString("workoutId", "")
                    for (i in 0 until workouts.length()) {
                        val workout = workouts.getJSONObject(i)
                        if (if (id.isNotEmpty()) workout.optString("id") == id
                            else workout.optString("name") == latest.optString("name")) {
                            index = i
                            break
                        }
                    }
                }
                workouts.getJSONObject((index + 1) % workouts.length()).getString("name")
            } catch (_: JSONException) {
                context.getString(R.string.widget_starter_workout)
            }
        }
    }
}
