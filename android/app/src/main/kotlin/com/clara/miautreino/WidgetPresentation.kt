package com.clara.miautreino

/** The primary action always follows the saved session, not the browsed page. */
internal data class WidgetPresentation(
    val primary: Int?,
    val secondary: List<Int>,
    val pageCount: Int,
)

internal fun widgetPresentation(
    total: Int,
    current: Int,
    page: Int,
    capacity: Int,
    active: Boolean,
): WidgetPresentation {
    if (total <= 0) return WidgetPresentation(null, emptyList(), 1)
    val primary = current.coerceIn(0, total - 1)
    val slots = capacity.coerceAtLeast(1)
    val candidates = if (active) {
        (1 until total).map { (primary + it) % total }
    } else (0 until total).toList()
    val pageSize = if (active) slots - 1 else slots
    if (pageSize <= 0) return WidgetPresentation(primary, emptyList(), 1)
    val pages = ((candidates.size + pageSize - 1) / pageSize).coerceAtLeast(1)
    val visible = candidates.drop(page.coerceIn(0, pages - 1) * pageSize).take(pageSize)
    return if (active) WidgetPresentation(primary, visible, pages)
    else WidgetPresentation(visible.firstOrNull(), visible.drop(1), pages)
}
