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
                val height = manager.getAppWidgetOptions(id)
                    .getInt(AppWidgetManager.OPTION_APPWIDGET_MIN_HEIGHT, 112)
                val usableHeight = (height / context.resources.configuration.fontScale.coerceAtLeast(1f)).toInt()
                val compact = layout == WidgetFormat.LEGACY || usableHeight < 145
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
                val primaryName = when {
                    resting && currentRow != null -> currentRow.optString("name")
                    allDone -> "Treino completo!"
                    row != null -> (if (row.optBoolean("done") && !resting) "✓ " else "") + row.optString("name")
                    else -> "Abra o Miau Treino"
                }
                val subtitle = when {
                    resting -> snap?.optString("afterRest").orEmpty()
                    allDone -> "Salve seu treino no app"
                    row != null -> {
                        val prescribed = row.optString("detail")
                        val sets = row.optInt("totalSets", 0)
                        val completed = row.optInt("completedSets", 0)
                        val detail = if (active != null && sets > 0) {
                            if (prescribed.contains(" × ")) {
                                val repsAndWeight = prescribed.substringAfter(" × ")
                                "$completed/$sets séries · " + repsAndWeight.substringBefore(" · ") +
                                    " reps" + if (repsAndWeight.contains(" · ")) " · " + repsAndWeight.substringAfter(" · ") else ""
                            } else "$completed/$sets séries · $prescribed"
                        } else prescribed
                        detail + if (!compact && row.optInt("rest") > 0) " · descanso ${row.optInt("rest")}s" else ""
                    }
                    else -> ""
                }

                val open = Intent(context, MainActivity::class.java).setAction(OPEN_TODAY)
                    .setData(Uri.parse("miau-widget://open/$id"))
                    .putExtra("workoutId", snap?.optString("workoutId").orEmpty())
                    .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
                val pending = PendingIntent.getActivity(context, id, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT)
                val revision = WidgetSessionCommands.revision(raw ?: snap?.toString().orEmpty())
                val views = RemoteViews(context.packageName, layout.resource).apply {
                    setTextViewText(R.id.widget_workout_name, name ?: context.getString(R.string.widget_empty))
                    setTextViewText(R.id.widget_title, when {
                        resting -> "Descanso · $done/$total exercícios"
                        active != null && total > 0 && done >= total -> "Treino completo"
                        active != null -> "Atual ${index + 1}/$total · $done feitos"
                        total > 0 -> "Treino sugerido · $total exercícios"
                        else -> context.getString(R.string.widget_title)
                    })
                    setTextViewText(R.id.widget_progress, progressSegments(snap?.optJSONArray("rows")))
                    setViewVisibility(R.id.widget_progress, if (total > 0 && !compact) View.VISIBLE else View.GONE)
                    setViewVisibility(R.id.widget_title, if (layout == WidgetFormat.LEGACY ||
                        (layout == WidgetFormat.SMALL && resting && usableHeight < 135)) View.GONE else View.VISIBLE)
                    setTextViewText(R.id.widget_current_name, primaryName)
                    setTextViewText(R.id.widget_detail, subtitle)
                    setViewVisibility(R.id.widget_detail, if (subtitle.isEmpty() || (layout == WidgetFormat.LEGACY && !resting)) View.GONE else View.VISIBLE)
                    setOnClickPendingIntent(R.id.widget_current_name, pending)
                    setOnClickPendingIntent(R.id.widget_detail, pending)
                    val countdown = resting && Build.VERSION.SDK_INT >= Build.VERSION_CODES.N
                    setViewVisibility(R.id.widget_rest, if (countdown) View.VISIBLE else View.GONE)
                    setChronometer(R.id.widget_rest, SystemClock.elapsedRealtime() + (restDeadline - now).coerceAtLeast(0L), if (layout == WidgetFormat.LEGACY || (layout == WidgetFormat.SMALL && usableHeight < 135)) "Desc. %s" else "%s", countdown)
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
                    val canSkip = canAct && restDeadline > 0L && currentRow != null
                    val undo = active?.optJSONObject("widgetUndo")?.optString("exerciseId")
                    val openAction = !canDone && !canSkip && (total > 0 || active != null)
                    val actionLabel = when {
                        canSkip -> if (compact) "Pular" else "Pular descanso"
                        canDone -> "Feito"
                        active == null && raw == null -> "Iniciar treino"
                        done >= total && total > 0 -> "Finalizar"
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
                    control(R.id.widget_undo, layout != WidgetFormat.LEGACY && canAct && restDeadline == 0L && !undo.isNullOrBlank(), "undo", undo.orEmpty())
                    val paging = !allDone && presentation.pageCount > 1 && restDeadline == 0L && !compact
                    setViewVisibility(R.id.widget_page, if (paging) View.VISIBLE else View.GONE)
                    setTextViewText(R.id.widget_page, "${page(context, id, active, snap).coerceIn(0, presentation.pageCount - 1) + 1}/${presentation.pageCount}")
                    control(R.id.widget_previous, paging, "previous")
                    control(R.id.widget_next, paging, "next")
                    control(R.id.widget_switch, layout != WidgetFormat.LEGACY && raw == null && catalog(context).size > 1, "switch")
                    control(R.id.widget_minus, canSkip && resting && !compact, "minus", currentRow?.optString("id").orEmpty())
                    control(R.id.widget_plus, canSkip && resting && !compact, "plus", currentRow?.optString("id").orEmpty())
                    val extraRows = intArrayOf(R.id.widget_row2, R.id.widget_row3, R.id.widget_row4)
                    val extraLabels = intArrayOf(R.id.widget_label2, R.id.widget_label3, R.id.widget_label4)
                    val extraActions = intArrayOf(R.id.widget_done2, R.id.widget_done3, R.id.widget_done4)
                    for (offset in 1..3) {
                        val extraIndex = presentation.secondary.getOrNull(offset - 1)
                        val extra = extraIndex?.let { snap?.optJSONArray("rows")?.optJSONObject(it) }
                        val visible = extra != null &&
                            restDeadline == 0L && done < total
                        setViewVisibility(extraRows[offset - 1], if (visible) View.VISIBLE else View.GONE)
                        if (visible && extra != null) {
                            val finished = extra.optBoolean("done")
                            setTextViewText(extraLabels[offset - 1], (if (finished) "✓ " else "") +
                                extra.optString("name") + "\n" + extra.optString("detail"))
                            setTextViewText(extraActions[offset - 1], if (finished) "✓" else "Feito")
                            setContentDescription(extraActions[offset - 1], if (finished)
                                "${extra.optString("name")} concluído" else "Concluir exercício ${extra.optString("name")}")
                            control(extraActions[offset - 1], canAct && !finished, "done", extra.optString("id"))
                            if (finished) {
                                setViewVisibility(extraActions[offset - 1], View.VISIBLE)
                                setOnClickPendingIntent(extraActions[offset - 1], pending)
                            }
                        }
                    }
                    val showHint = (layout == WidgetFormat.SQUARE || layout == WidgetFormat.TALL) &&
                        usableHeight >= 240 && (presentation.secondary.isNotEmpty() || resting || allDone)
                    setViewVisibility(R.id.widget_hint, if (showHint) View.VISIBLE else View.GONE)
                    setTextViewText(R.id.widget_hint, when {
                        active != null && done == total && total > 0 -> "Miau! Treino completo"
                        resting -> "Hora de recuperar as energias"
                        active != null && !canAct -> "Abra o app para continuar"
                        active != null -> "Outros exercícios"
                        else -> "Prévia da ficha"
                    })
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
                        if (visible && choice != null) {
                            val selected = choice.optString("workoutId") == snap?.optString("workoutId")
                            setTextViewText(choiceIds[i], (if (selected) "✓ " else "") + choice.optString("name"))
                            setContentDescription(choiceIds[i], (if (selected) "Ficha selecionada: " else "Selecionar ficha: ") + choice.optString("name"))
                        }
                    }
                    applyPalette(context, this, prefs(context).getBoolean("flutter.miau_widget_neutral_v1", false))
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

        private fun applyPalette(context: Context, views: RemoteViews, neutral: Boolean) {
            // On Android 12+, colors and drawables resolve together in the launcher.
            // Older RemoteViews require literal text colors: choose non-qualified
            // drawables from the same palette so launcher re-inflation can't mix modes.
            val legacyNight = Build.VERSION.SDK_INT < Build.VERSION_CODES.S &&
                (context.resources.configuration.uiMode and Configuration.UI_MODE_NIGHT_MASK) ==
                Configuration.UI_MODE_NIGHT_YES
            fun palette(dayPink: Int, dayNeutral: Int, nightPink: Int, nightNeutral: Int): Int =
                if (legacyNight) {
                    if (neutral) nightNeutral else nightPink
                } else {
                    if (neutral) dayNeutral else dayPink
                }

            fun foreground(id: Int, method: String, color: Int) {
                if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
                    views.setColor(id, method, color)
                } else if (method == "setTextColor") {
                    views.setTextColor(id, context.getColor(color))
                } else {
                    views.setInt(id, method, context.getColor(color))
                }
            }

            val ink = palette(R.color.widget_ink, R.color.widget_neutral_ink,
                R.color.widget_night_ink, R.color.widget_night_neutral_ink)
            val muted = palette(R.color.widget_muted, R.color.widget_neutral_muted,
                R.color.widget_night_muted, R.color.widget_night_neutral_muted)
            val accent = palette(R.color.widget_accent, R.color.widget_neutral_accent,
                R.color.widget_night_accent, R.color.widget_night_neutral_accent)
            val onAccent = palette(R.color.widget_on_accent, R.color.widget_neutral_on_accent,
                R.color.widget_night_on_accent, R.color.widget_night_neutral_on_accent)
            val panel = palette(R.drawable.workout_widget_background, R.drawable.widget_neutral_background,
                R.drawable.widget_night_background, R.drawable.widget_night_neutral_background)
            val card = palette(R.drawable.widget_primary_card, R.drawable.widget_neutral_primary_card,
                R.drawable.widget_night_primary_card, R.drawable.widget_night_neutral_primary_card)
            val control = palette(R.drawable.widget_button, R.drawable.widget_neutral_button,
                R.drawable.widget_night_button, R.drawable.widget_night_neutral_button)
            val action = palette(R.drawable.widget_primary_button, R.drawable.widget_neutral_primary_button,
                R.drawable.widget_night_primary_button, R.drawable.widget_night_neutral_primary_button)
            val row = palette(R.drawable.widget_row_background, R.drawable.widget_neutral_row,
                R.drawable.widget_night_row_background, R.drawable.widget_night_neutral_row)

            views.setInt(R.id.workout_widget, "setBackgroundResource", panel)
            views.setInt(R.id.widget_primary, "setBackgroundResource", card)
            intArrayOf(R.id.widget_row2, R.id.widget_row3, R.id.widget_row4).forEach {
                views.setInt(it, "setBackgroundResource", row)
            }
            intArrayOf(R.id.widget_workout_name, R.id.widget_progress, R.id.widget_current_name,
                R.id.widget_label2, R.id.widget_label3, R.id.widget_label4).forEach {
                foreground(it, "setTextColor", ink)
            }
            intArrayOf(R.id.widget_title, R.id.widget_detail, R.id.widget_hint, R.id.widget_page).forEach {
                foreground(it, "setTextColor", muted)
            }
            intArrayOf(R.id.widget_switch, R.id.widget_undo, R.id.widget_done2, R.id.widget_done3,
                R.id.widget_done4, R.id.widget_previous, R.id.widget_next, R.id.widget_minus, R.id.widget_plus,
                R.id.widget_choice1, R.id.widget_choice2, R.id.widget_choice3, R.id.widget_choice4).forEach {
                foreground(it, "setTextColor", ink)
                views.setInt(it, "setBackgroundResource", control)
            }
            foreground(R.id.widget_rest, "setTextColor", accent)
            foreground(R.id.widget_paw, "setColorFilter", accent)
            foreground(R.id.widget_action, "setTextColor", onAccent)
            views.setInt(R.id.widget_action, "setBackgroundResource", action)
        }

        private fun progressSegments(rows: JSONArray?): CharSequence {
            val count = rows?.length() ?: 0
            if (count == 0 || rows == null) return ""
            val shown = minOf(count, 12)
            val symbols = (0 until shown).joinToString(" ") {
                if (rows.optJSONObject(it)?.optBoolean("done") == true) "●" else "○"
            }
            return if (count > shown) "$symbols +${count - shown}" else symbols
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
