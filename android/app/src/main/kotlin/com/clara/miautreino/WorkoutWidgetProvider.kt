package com.clara.miautreino

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.widget.RemoteViews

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

        // Flutter owns the rotation rule; Android only renders its cached result.
        private fun workoutName(context: Context): String? {
            val preferences = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val suggestion = preferences.getString("flutter.miau_treino_widget_next_workout_v1", null)
            if (suggestion != null) return suggestion.ifEmpty { null }
            return if (preferences.contains("flutter.miau_treino_data_v1")) {
                context.getString(R.string.widget_open_app)
            } else {
                context.getString(R.string.widget_starter_workout)
            }
        }
    }
}
