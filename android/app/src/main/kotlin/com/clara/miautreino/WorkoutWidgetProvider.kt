package com.clara.miautreino

import android.app.AlarmManager
import android.app.PendingIntent
import android.appwidget.AppWidgetManager
import android.appwidget.AppWidgetProvider
import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.res.Configuration
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.SystemClock
import android.view.View
import android.widget.RemoteViews
import android.widget.Toast
import org.json.JSONArray
import org.json.JSONObject

open class WorkoutWidgetProvider : AppWidgetProvider() {
    override fun onUpdate(context: Context, manager: AppWidgetManager, ids: IntArray) = refresh(context)

    override fun onAppWidgetOptionsChanged(context: Context, manager: AppWidgetManager, id: Int, options: Bundle) = refresh(context)

    override fun onDeleted(context: Context, ids: IntArray) {
        val edit = selections(context).edit()
        ids.forEach { edit.remove("workout:$it").remove("page:$it").remove("scope:$it") }
        edit.apply()
        refresh(context)
    }

    override fun onReceive(context: Context, intent: Intent) {
        super.onReceive(context, intent)
        when (intent.action) {
            Intent.ACTION_DATE_CHANGED, Intent.ACTION_TIME_CHANGED,
            Intent.ACTION_TIMEZONE_CHANGED, Intent.ACTION_MY_PACKAGE_REPLACED,
            Intent.ACTION_BOOT_COMPLETED, REFRESH_REST -> refresh(context)
            COMMAND -> {
                val widgetId = intent.getIntExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, -1)
                val manager = AppWidgetManager.getInstance(context)
                val ids = allIds(context, manager)
                val parts = intent.data?.pathSegments ?: return
                if (widgetId !in ids || parts.size != 3 ||
                    intent.data?.authority != widgetId.toString()) return
                when (parts[1]) {
                    "previous", "next", "switch", "select" -> navigate(context, widgetId, parts[0], parts[1], parts[2])
                    else -> {
                        val result = WidgetSessionCommands.execute(context, parts[0], parts[1], parts[2])
                        val message = when (result) {
                            WidgetCommandResult.APPLIED -> null
                            WidgetCommandResult.BLOCKED -> "Treino ocupado. Abra o Miau Treino para continuar."
                            WidgetCommandResult.STALE -> "Widget atualizado. Confira o exercício e tente novamente."
                            WidgetCommandResult.FAILED -> "Não foi possível salvar. Tente novamente."
                        }
                        if (message != null) Toast.makeText(context, message, Toast.LENGTH_SHORT).show()
                        if (result == WidgetCommandResult.APPLIED && parts[1] in setOf("done", "undo", "skip")) {
                            val editor = selections(context).edit()
                            ids.forEach { editor.remove("scope:$it").remove("page:$it") }
                            editor.apply()
                        }
                    }
                }
                refresh(context)
            }
        }
    }

    companion object {
        const val OPEN_TODAY = "com.clara.miautreino.OPEN_TODAY"
        private const val COMMAND = "com.clara.miautreino.WIDGET_COMMAND"
        private const val REFRESH_REST = "com.clara.miautreino.WIDGET_REST_REFRESH"
        private const val ACTIVE = "flutter.miau_treino_active_session_v1"
        private fun allIds(context: Context, manager: AppWidgetManager): IntArray =
            listOf(WorkoutWidgetProvider::class.java, WideWorkoutWidgetProvider::class.java,
                SquareWorkoutWidgetProvider::class.java, TallWorkoutWidgetProvider::class.java)
                .flatMap { manager.getAppWidgetIds(ComponentName(context, it)).toList() }
                .distinct().toIntArray()

        private fun format(manager: AppWidgetManager, id: Int): WidgetFormat {
            val options = manager.getAppWidgetOptions(id)
            val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 140)
            val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 112)
            return widgetFormat(width, height)
        }

        private fun prefs(context: Context) = context.getSharedPreferences("FlutterSharedPreferences", Context.MODE_PRIVATE)
        private fun selections(context: Context) = context.getSharedPreferences("miau_widget_selection", Context.MODE_PRIVATE)

        fun clearSelections(context: Context) { selections(context).edit().clear().apply() }

        private fun catalog(context: Context): List<JSONObject> {
            val raw = prefs(context).getString("flutter.miau_treino_widget_catalog_v1", null) ?: return emptyList()
            val array = runCatching { JSONArray(raw) }.getOrNull() ?: return emptyList()
            return (0 until array.length()).mapNotNull { array.optJSONObject(it) }
        }

        private fun snapshot(context: Context, id: Int, active: JSONObject?): JSONObject? {
            if (active != null) return active.optJSONObject("widget")
            val chosen = selections(context).getString("workout:$id", null)
            return catalog(context).firstOrNull { it.optString("workoutId") == chosen }
                ?: parse(prefs(context).getString("flutter.miau_treino_widget_suggestion_v1", null))
        }

        private fun scope(active: JSONObject?, snapshot: JSONObject?): String =
            "v2:" + (active?.optString("id") ?: "preview") + ":" + (snapshot?.optString("workoutId") ?: "")

        private fun page(context: Context, id: Int, active: JSONObject?, snapshot: JSONObject?): Int {
            val store = selections(context)
            return if (store.getString("scope:$id", null) == scope(active, snapshot)) {
                store.getInt("page:$id", 0).coerceAtLeast(0)
            } else 0
        }

        private fun capacity(context: Context, manager: AppWidgetManager, id: Int, selectedFormat: WidgetFormat): Int {
            val height = manager.getAppWidgetOptions(id)
                .getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 112)
            return widgetRowCapacity(selectedFormat, height, context.resources.configuration.fontScale)
        }

        private fun navigate(context: Context, id: Int, expected: String, action: String, target: String) {
            val raw = prefs(context).getString(ACTIVE, null)
            val active = parse(raw)
            val snap = snapshot(context, id, active) ?: return
            val revision = WidgetSessionCommands.revision(raw ?: snap.toString())
            if (revision != expected) return
            val store = selections(context)
            if (action == "switch" || action == "select") {
                if (active != null || raw != null) return
                val options = catalog(context)
                if (options.size < 2) return
                val current = options.indexOfFirst { it.optString("workoutId") == snap.optString("workoutId") }
                val next = if (action == "select") {
                    options.firstOrNull { it.optString("workoutId") == target }
                        ?.optString("workoutId") ?: return
                } else options[(current + 1) % options.size].optString("workoutId")
                store.edit().putString("workout:$id", next).remove("scope:$id").remove("page:$id").apply()
            } else {
                if (snap.optLong("deadline") > 0L) return
                val size = snap.optJSONArray("rows")?.length() ?: 0
                if (size < 2) return
                val manager = AppWidgetManager.getInstance(context)
                val presentation = widgetPresentation(
                    size, snap.optInt("index", 0), 0,
                    capacity(context, manager, id, format(manager, id)), active != null,
                )
                val pages = presentation.pageCount
                if (pages <= 1) return
                val current = page(context, id, active, snap).coerceIn(0, pages - 1)
                val next = if (action == "next") (current + 1) % pages
                    else (current + pages - 1) % pages
                store.edit().putString("scope:$id", scope(active, snap)).putInt("page:$id", next).apply()
            }
        }

        fun refresh(context: Context) {
            val manager = AppWidgetManager.getInstance(context)
            val ids = allIds(context, manager)
            if (ids.isEmpty()) {
                scheduleRefresh(context, 0L)
                return
            }
            var raw = prefs(context).getString(ACTIVE, null)
            var active = parse(raw)
            var activeView = active?.optJSONObject("widget")
            val now = System.currentTimeMillis()
            val deadline = activeView?.optLong("deadline") ?: 0L
            if (raw != null && deadline in 1..now && WidgetSessionCommands.canWrite(context)) {
                val before = raw
                val index = activeView?.optInt("index", 0) ?: 0
                activeView?.optJSONArray("rows")?.optJSONObject(index)?.optString("id")?.let {
                    WidgetSessionCommands.execute(context, WidgetSessionCommands.revision(before), "expire", it)
                }
                raw = prefs(context).getString(ACTIVE, null)
                if (before != raw) {
                    val editor = selections(context).edit()
                    ids.forEach { editor.remove("scope:$it").remove("page:$it") }
                    editor.apply()
                }
                active = parse(raw)
                activeView = active?.optJSONObject("widget")
            }
            scheduleRefresh(context, activeView?.optLong("deadline") ?: 0L)
            for (id in ids) {
                val snap = snapshot(context, id, active)
                val restDeadline = snap?.optLong("deadline") ?: 0L
                val resting = restDeadline > now
                val total = snap?.optInt("total", 0) ?: 0
                val done = snap?.optInt("done", 0) ?: 0
                val current = snap?.optInt("index", 0) ?: 0
                val layout = format(manager, id)
                val options = manager.getAppWidgetOptions(id)
                val height = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 112)
                val width = options.getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_WIDTH, 140)
                val fontScale = context.resources.configuration.fontScale.coerceAtLeast(1f)
                val usableHeight = (height / fontScale).toInt()
                val usableWidth = (width / fontScale).toInt()
                val large = layout == WidgetFormat.SQUARE || layout == WidgetFormat.TALL
                val secondaryActions = widgetFitsSecondaryActions(layout, usableWidth, usableHeight)
                val displayCurrent = if (restDeadline > 0 && !resting)
                    snap?.optInt("afterRestIndex", current) ?: current else current
                val presentation = widgetPresentation(
                    total, displayCurrent, page(context, id, active, snap),
                    capacity(context, manager, id, layout), active != null,
                )
                val index = presentation.primary ?: 0
                val row = snap?.optJSONArray("rows")?.optJSONObject(index)
                val currentRow = snap?.optJSONArray("rows")?.optJSONObject(current)
                val name = snap?.optString("name")?.takeIf { it.isNotEmpty() }
                    ?: active?.optJSONObject("workout")?.optString("name")?.takeIf { it.isNotEmpty() }
                    ?: workoutName(context)
                val allDone = active != null && total > 0 && done >= total
                val running = active != null && !resting && !allDone && row != null
                val hasTimer = resting && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N
                val sets = row?.optInt("totalSets", 0) ?: 0
                val completedSets = row?.optInt("completedSets", 0) ?: 0
                val rows = snap?.optJSONArray("rows")
                val primaryName = when {
                    resting && !hasTimer -> "Descanso"
                    allDone -> "Treino completo!"
                    running -> row?.optString("name").orEmpty()
                    total == 0 -> "Abra o Miau Treino"
                    large -> row?.optString("name").orEmpty()
                    else -> ""
                }
                val subtitle = when {
                    resting -> widgetRestHint(snap?.optString("afterRest").orEmpty())
                    allDone -> "Salve seu treino no app"
                    running -> widgetSeriesLabel(
                        sets, completedSets, row?.optString("detail").orEmpty(),
                        wide = usableWidth >= 210,
                    )
                    total > 0 -> if (total == 1) "1 exercício" else "$total exercícios"
                    else -> ""
                }
                val nextPending = if (!running || total < 2 || rows == null) null else
                    (1 until total).firstNotNullOfOrNull { offset ->
                        val next = rows.optJSONObject((current + offset) % total)
                        next?.optString("name")?.takeIf { it.isNotBlank() && !next.optBoolean("done") }
                    }

                val open = Intent(context, MainActivity::class.java).setAction(OPEN_TODAY)
                    .setData(Uri.parse("miau-widget://open/$id"))
                    .putExtra("workoutId", snap?.optString("workoutId").orEmpty())
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                val pending = PendingIntent.getActivity(context, id, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                val revision = WidgetSessionCommands.revision(raw ?: snap?.toString().orEmpty())
                val views = RemoteViews(context.packageName, layout.resource).apply {
                    val workoutLabel = name ?: context.getString(R.string.widget_empty)
                    val badge = when {
                        resting -> "Descanso"
                        running && usableWidth >= 195 -> "Em andamento"
                        else -> ""
                    }
                    setTextViewText(R.id.widget_workout_name,
                        if (badge.isEmpty()) workoutLabel else "$workoutLabel · $badge")
                    setViewVisibility(R.id.widget_title, View.GONE)
                    val showProgress = running && sets > 1 && usableHeight >= 130
                    setTextViewText(R.id.widget_progress, widgetSeriesMarks(sets, completedSets))
                    setContentDescription(R.id.widget_progress, "$completedSets de $sets séries concluídas")
                    setViewVisibility(R.id.widget_progress, if (showProgress) View.VISIBLE else View.GONE)
                    setTextViewText(R.id.widget_current_name, primaryName)
                    setViewVisibility(R.id.widget_current_name,
                        if (primaryName.isEmpty()) View.GONE else View.VISIBLE)
                    setTextViewText(R.id.widget_detail, subtitle)
                    setViewVisibility(R.id.widget_detail,
                        if (subtitle.isEmpty()) View.GONE else View.VISIBLE)
                    val showNext = nextPending != null && layout == WidgetFormat.WIDE &&
                        usableHeight >= 108 && usableWidth >= 210
                    setTextViewText(R.id.widget_up_next, nextPending?.let { "A seguir: $it" }.orEmpty())
                    setViewVisibility(R.id.widget_up_next, if (showNext) View.VISIBLE else View.GONE)
                    setOnClickPendingIntent(R.id.widget_current_name, pending)
                    setOnClickPendingIntent(R.id.widget_detail, pending)
                    setOnClickPendingIntent(R.id.widget_up_next, pending)
                    setViewVisibility(R.id.widget_rest, if (hasTimer) View.VISIBLE else View.GONE)
                    setChronometer(R.id.widget_rest, SystemClock.elapsedRealtime() +
                        (restDeadline - now).coerceAtLeast(0L), "%s", hasTimer)
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.N) setChronometerCountDown(R.id.widget_rest, true)
                    setOnClickPendingIntent(R.id.workout_widget, pending)
                    setOnClickPendingIntent(R.id.widget_primary, pending)
                    setOnClickPendingIntent(R.id.widget_rest, pending)
                    fun control(view: Int, visible: Boolean, action: String, target: String = "-") {
                        setViewVisibility(view, if (visible) View.VISIBLE else View.GONE)
                        if (visible) setOnClickPendingIntent(view, command(context, id, revision, action, target))
                    }
                    val canAct = raw != null && active != null && WidgetSessionCommands.canWrite(context)
                    val canDone = canAct && restDeadline == 0L && row?.optBoolean("done") == false
                    val canSkip = canAct && resting && currentRow != null
                    val undo = active?.optJSONObject("widgetUndo")?.optString("exerciseId")
                    val openAction = !canDone && !canSkip && (total > 0 || active != null)
                    val actionLabel = when {
                        canSkip -> "Pular descanso"
                        canDone -> "Concluir exercício"
                        active == null && raw == null -> "Começar treino"
                        done >= total && total > 0 -> "Finalizar treino"
                        else -> "Abrir treino"
                    }
                    setTextViewText(R.id.widget_action, actionLabel)
                    setContentDescription(R.id.widget_action, when {
                        canSkip -> "Pular descanso"
                        canDone -> "Concluir exercício ${row?.optString("name").orEmpty()}"
                        else -> actionLabel
                    })
                    control(R.id.widget_action, layout != WidgetFormat.LEGACY && (canDone || canSkip), if (canSkip) "skip" else "done",
                        (if (canSkip) currentRow else row)?.optString("id").orEmpty())
                    if (layout != WidgetFormat.LEGACY && openAction) {
                        setViewVisibility(R.id.widget_action, View.VISIBLE)
                        setOnClickPendingIntent(R.id.widget_action, pending)
                    }
                    val showOpen = canDone && secondaryActions
                    setViewVisibility(R.id.widget_open_session, if (showOpen) View.VISIBLE else View.GONE)
                    if (showOpen) setOnClickPendingIntent(R.id.widget_open_session, pending)
                    control(R.id.widget_undo, layout != WidgetFormat.LEGACY && canAct &&
                        restDeadline == 0L && !undo.isNullOrBlank() && usableWidth >= 104,
                        "undo", undo.orEmpty())
                    val paging = large && !allDone && presentation.pageCount > 1 &&
                        restDeadline == 0L && usableHeight >= 245
                    setViewVisibility(R.id.widget_page, if (paging) View.VISIBLE else View.GONE)
                    setTextViewText(R.id.widget_page, "${page(context, id, active, snap).coerceIn(0, presentation.pageCount - 1) + 1}/${presentation.pageCount}")
                    control(R.id.widget_previous, paging, "previous")
                    control(R.id.widget_next, paging, "next")
                    control(R.id.widget_switch, layout != WidgetFormat.LEGACY && raw == null && catalog(context).size > 1, "switch")
                    setViewVisibility(R.id.widget_minus, View.GONE)
                    control(R.id.widget_plus, canSkip && resting && secondaryActions, "plus", currentRow?.optString("id").orEmpty())
                    val extraRows = intArrayOf(R.id.widget_row2, R.id.widget_row3, R.id.widget_row4)
                    val extraLabels = intArrayOf(R.id.widget_label2, R.id.widget_label3, R.id.widget_label4)
                    val extraActions = intArrayOf(R.id.widget_done2, R.id.widget_done3, R.id.widget_done4)
                    val upcoming = if (large && restDeadline == 0L && done < total) {
                        presentation.secondary.mapNotNull { rows?.optJSONObject(it) }
                            .filter { !it.optBoolean("done") }
                    } else emptyList()
                    for (offset in extraRows.indices) {
                        val extra = upcoming.getOrNull(offset)
                        setViewVisibility(extraRows[offset], if (extra != null) View.VISIBLE else View.GONE)
                        setViewVisibility(extraActions[offset], View.GONE)
                        if (extra != null) {
                            setTextViewText(extraLabels[offset], extra.optString("name"))
                            setOnClickPendingIntent(extraRows[offset], pending)
                        }
                    }
                    val showHint = upcoming.isNotEmpty() && usableHeight >= 240
                    setViewVisibility(R.id.widget_hint, if (showHint) View.VISIBLE else View.GONE)
                    setTextViewText(R.id.widget_hint, if (active != null) "A seguir" else "Prévia da ficha")
                    val choices = catalog(context)
                    val chosen = choices.indexOfFirst { it.optString("workoutId") == snap?.optString("workoutId") }
                    val choiceIds = intArrayOf(R.id.widget_choice1, R.id.widget_choice2, R.id.widget_choice3, R.id.widget_choice4)
                    val showChoices = layout == WidgetFormat.TALL && raw == null && choices.size > 1 && usableHeight >= 350
                    setViewVisibility(R.id.widget_choices, if (showChoices) View.VISIBLE else View.GONE)
                    val start = (chosen.coerceAtLeast(0) / 4) * 4
                    for (i in choiceIds.indices) {
                        val choice = choices.getOrNull(start + i)
                        val visible = showChoices && choice != null
                        control(choiceIds[i], visible, "select", choice?.optString("workoutId").orEmpty())
                        if (showChoices && choice != null) {
                            val selected = choice.optString("workoutId") == snap?.optString("workoutId")
                            setTextViewText(choiceIds[i], (if (selected) "✓ " else "") + choice.optString("name"))
                            setContentDescription(choiceIds[i], (if (selected) "Ficha selecionada: " else "Selecionar ficha: ") + choice.optString("name"))
                        }
                    }
                    applyPalette(context, this)
                }
                manager.updateAppWidget(id, views)
            }
        }

        // One silent refresh alarm for all widgets, independent of sound/notification settings.
        // No repeating per-second work; the launcher renders the countdown itself.
        private fun scheduleRefresh(context: Context, deadline: Long) {
            val alarm = context.getSystemService(Context.ALARM_SERVICE) as AlarmManager
            val intent = Intent(context, WorkoutWidgetProvider::class.java).setAction(REFRESH_REST)
            val pending = PendingIntent.getBroadcast(context, 6199, intent, PendingIntent.FLAG_IMMUTABLE)
            if (deadline <= System.currentTimeMillis()) {
                alarm.cancel(pending)
                return
            }
            if (RestAlarm.canScheduleExactly(context)) {
                try {
                    alarm.setExactAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, deadline, pending)
                    return
                } catch (_: SecurityException) { /* Permission revoked. */ }
            }
            alarm.setAndAllowWhileIdle(AlarmManager.RTC_WAKEUP, deadline, pending)
        }

        private fun applyPalette(context: Context, views: RemoteViews) {
            val preferences = prefs(context)
            val launcherRoutesNight = Build.VERSION.SDK_INT >= Build.VERSION_CODES.S
            val theme = resolveWidgetTheme(
                preferences.getString("flutter.miau_palette", null),
                preferences.getString("flutter.theme_mode", null),
                (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
                    Configuration.UI_MODE_NIGHT_YES,
                launcherRoutesNight,
            )
            fun foreground(id: Int, method: String, role: (WidgetTheme) -> Int) {
                val light = role(theme.light)
                val dark = role(theme.dark)
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S && light != dark) {
                    // Resolve against the same launcher's configuration as system drawables.
                    views.setColorInt(id, method, light, dark)
                } else if (method == "setTextColor") {
                    views.setTextColor(id, light)
                } else {
                    views.setInt(id, method, light)
                }
            }

            views.setInt(R.id.workout_widget, "setBackgroundResource", theme.surfaces.panel)
            views.setInt(R.id.widget_primary, "setBackgroundResource", theme.surfaces.card)
            intArrayOf(R.id.widget_row2, R.id.widget_row3, R.id.widget_row4).forEach {
                views.setInt(it, "setBackgroundResource", theme.surfaces.row)
            }
            intArrayOf(R.id.widget_workout_name, R.id.widget_progress, R.id.widget_current_name,
                R.id.widget_label2, R.id.widget_label3, R.id.widget_label4).forEach {
                foreground(it, "setTextColor", WidgetTheme::ink)
            }
            intArrayOf(R.id.widget_title, R.id.widget_detail, R.id.widget_hint, R.id.widget_page,
                R.id.widget_up_next).forEach {
                foreground(it, "setTextColor", WidgetTheme::muted)
            }
            intArrayOf(R.id.widget_switch, R.id.widget_undo, R.id.widget_done2, R.id.widget_done3,
                R.id.widget_done4, R.id.widget_previous, R.id.widget_next, R.id.widget_minus,
                R.id.widget_plus, R.id.widget_choice1, R.id.widget_choice2, R.id.widget_choice3,
                R.id.widget_choice4, R.id.widget_open_session).forEach {
                foreground(it, "setTextColor", WidgetTheme::controlInk)
                views.setInt(it, "setBackgroundResource", theme.surfaces.control)
            }
            foreground(R.id.widget_rest, "setTextColor", WidgetTheme::accent)
            foreground(R.id.widget_paw, "setColorFilter", WidgetTheme::accent)
            foreground(R.id.widget_action, "setTextColor", WidgetTheme::onAccent)
            views.setInt(R.id.widget_action, "setBackgroundResource", theme.surfaces.action)
        }

        private fun command(context: Context, id: Int, revision: String, action: String, exerciseId: String): PendingIntent {
            val uri = Uri.Builder().scheme("miau-widget").authority(id.toString())
                .appendPath(revision).appendPath(action).appendPath(exerciseId).build()
            val intent = Intent(context, WorkoutWidgetProvider::class.java)
                .setAction(COMMAND).setData(uri).putExtra(AppWidgetManager.EXTRA_APPWIDGET_ID, id)
            return PendingIntent.getBroadcast(context, id, intent, PendingIntent.FLAG_IMMUTABLE)
        }

        private fun parse(value: String?): JSONObject? =
            value?.takeIf { it.isNotBlank() }?.let { runCatching { JSONObject(it) }.getOrNull() }

        private fun workoutName(context: Context): String? {
            val preferences = prefs(context)
            val suggestion = preferences.getString("flutter.miau_treino_widget_next_workout_v1", null)
            if (suggestion != null) return suggestion.ifEmpty { null }
            return if (preferences.contains("flutter.miau_treino_data_v1")) context.getString(R.string.widget_open_app)
                else context.getString(R.string.widget_starter_workout)
        }
    }
}

class WideWorkoutWidgetProvider : WorkoutWidgetProvider()
class SquareWorkoutWidgetProvider : WorkoutWidgetProvider()
class TallWorkoutWidgetProvider : WorkoutWidgetProvider()
