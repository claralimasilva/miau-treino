package com.clara.miautreino

import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import org.json.JSONObject

class WorkoutWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) {
        update(context, manager, ids)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            Intent.ACTION_DATE_CHANGED, Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED, Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_BOOT_COMPLETED -> refresh(context)
            COMMAND -> {
                val widgetId = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, -1)
                val manager = AppWidgetManager.getInstance(context)
                val ids = manager.getAppWidgetIds(ComponentName(context, WorkoutWidgetProvider::class.java))
                val parts = intent.data?.pathSegments ?: return
                if (widgetId in ids && parts.size == 3) {
                    WidgetSessionCommands.execute(context, parts[0], parts[1], parts[2])
                    refresh(context)
                }
            }
        }
    }

    companion object {
        const val OPEN_TODAY = "com.clara.miautreino.OPEN_TODAY"
        private const val COMMAND = "com.clara.miautreino.WIDGET_COMMAND"

        fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = manager.getAppWidgetIds(ComponentName(context, WorkoutWidgetProvider::class.java))
            update(context, manager, ids)
        }

        private fun update(context: Context, manager: AppWidgetManager, ids: IntArray) {
            if (ids.isEmpty()) return
            val preferences = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
            val raw = preferences.getString("flutter.miau_treino_active_session_v1", null)
            val active = parse(raw)
            val snapshot = active?.optJSONObject("widget") ?: if (active == null) {
                parse(preferences.getString("flutter.miau_treino_widget_suggestion_v1", null))
            } else null
            val name = snapshot?.optString("name")?.takeIf { it.isNotEmpty() }
                ?: active?.optJSONObject("workout")?.optString("name")?.takeIf { it.isNotEmpty() }
                ?: workoutName(context)
            val now = System.currentTimeMillis()
            val deadline = snapshot?.optLong("deadline", 0L) ?: 0L
            val resting = deadline > now
            val total = snapshot?.optInt("total", 0) ?: 0
            val done = snapshot?.optInt("done", 0) ?: 0
            val index = if (deadline > 0 && !resting) {
                snapshot?.optInt("afterRestIndex", -1) ?: -1
            } else snapshot?.optInt("index", 0) ?: 0
            val row = snapshot?.optJSONArray("rows")?.optJSONObject(index)
            val subtitle = when {
                resting -> snapshot?.optString("afterRest").orEmpty()
                active != null && total > 0 && done >= total -> "Abra o app para finalizar"
                row != null -> row.optString("name") + " · " + row.optString("detail")
                else -> ""
            }
            val openApp = Intent(context, MainActivity::class.java)
                .setAction(OPEN_TODAY)
                .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
            val pending = PendingIntent.getActivity(context, 6100, openApp, PendingIntent.FLAG_IMMUTABLE)
            for (id in ids) {
            val views = RemoteViews(context.packageName, R.layout.workout_widget).apply {
                setTextViewText(R.id.widget_workout_name, name ?: context.getString(R.string.widget_empty))
                setTextViewText(R.id.widget_title, if (active != null) "Treino em andamento · $done/$total" else context.getString(R.string.widget_title))
                setTextViewText(R.id.widget_detail, subtitle)
                setViewVisibility(R.id.widget_detail, if (subtitle.isEmpty()) View.GONE else View.VISIBLE)
                val countdown = resting && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N
                setViewVisibility(R.id.widget_rest, if (countdown) View.VISIBLE else View.GONE)
                setChronometer(R.id.widget_rest, SystemClock.elapsedRealtime() + (deadline - now).coerceAtLeast(0L), "Descanso: %s", countdown)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) {
                    setChronometerCountDown(R.id.widget_rest, true)
                }
                setOnClickPendingIntent(R.id.workout_widget, pending)
                val currentRow = snapshot?.let {
                    it.optJSONArray("rows")?.optJSONObject(it.optInt("index", 0))
                }
                val canAct = raw != null && active != null && currentRow != null &&
                    WidgetSessionCommands.canWrite()
                val canDone = canAct && deadline == 0L && currentRow?.optBoolean("done") == false
                val canSkip = canAct && deadline > 0L
                val undo = active?.optJSONObject("widgetUndo")?.optString("exerciseId")
                val canUndo = canAct && deadline == 0L && !undo.isNullOrBlank()
                setViewVisibility(R.id.widget_action, if (canDone || canSkip) View.VISIBLE else View.GONE)
                setViewVisibility(R.id.widget_undo, if (canUndo) View.VISIBLE else View.GONE)
                if (raw != null) {
                    val revision = WidgetSessionCommands.revision(raw)
                    if (canDone || canSkip) {
                        setTextViewText(R.id.widget_action, if (canSkip) "Pular descanso" else "Feito")
                        setOnClickPendingIntent(R.id.widget_action, command(context, id, revision,
                            if (canSkip) "skip" else "done", currentRow!!.getString("id")))
                    }
                    if (canUndo) {
                        setOnClickPendingIntent(R.id.widget_undo, command(context, id, revision, "undo", undo!!))
                    }
                }
            }
            manager.updateAppWidget(id, views)
            }
        }

        private fun command(context: Context, id: Int, revision: String, action: String, exerciseId: String): PendingIntent {
            val uri = Uri.Builder().scheme("miau-widget").authority(id.toString())
                .appendPath(revision).appendPath(action).appendPath(exerciseId).build()
            val intent = Intent(context, WorkoutWidgetProvider::class.java)
                .setAction(COMMAND).setData(uri)
                .putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
            return PendingIntent.getBroadcast(context, id, intent, PendingIntent.FLAG_IMMUTABLE)
        }

        private fun parse(value: String?): JSONObject? =
            value?.takeIf { it.isNotBlank() }?.let { runCatching { JSONObject(it) }.getOrNull() }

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
