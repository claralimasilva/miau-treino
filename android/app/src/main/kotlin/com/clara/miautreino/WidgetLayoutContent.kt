package com.clara.miautreino

internal fun widgetFitsSecondaryActions(format: WidgetFormat, usableWidth: Int, usableHeight: Int): Boolean =
    format != WidgetFormat.LEGACY && format != WidgetFormat.SMALL &&
        usableWidth >= 220 && usableHeight >= 108

internal fun widgetRestHint(detail: String): String {
    if (detail.isBlank()) return ""
    return if (detail.startsWith("Próxima: ") || detail.startsWith("Próximo: ")) {
        "A seguir: " + detail.substringAfter(": ")
    } else detail
}

internal fun widgetSeriesLabel(sets: Int, completed: Int, prescribed: String, wide: Boolean): String {
    if (sets <= 0) return prescribed
    val series = "Série ${(completed + 1).coerceIn(1, sets)} de $sets"
    val payload = when {
        prescribed.contains(" × ") -> prescribed.substringAfter(" × ").substringBefore(" · ")
            .let { if (it.endsWith(" s")) it else "$it reps" }
        else -> prescribed.substringBefore(" · ")
    }
    return if (wide && payload.isNotBlank()) "$series · $payload" else series
}

internal fun widgetSeriesMarks(sets: Int, completed: Int): String {
    val shown = sets.coerceIn(0, 8)
    return (0 until shown).joinToString(" ") { index ->
        if (index <= completed.coerceAtLeast(0)) "●" else "○"
    } + if (sets > shown) " +${sets - shown}" else ""
}
