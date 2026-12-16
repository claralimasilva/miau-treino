package com.clara.miautreino

internal enum class WidgetFormat(val rows: Int, val resource: Int) {
    LEGACY(1, R.layout.workout_widget_legacy),
    SMALL(1, R.layout.workout_widget),
    WIDE(2, R.layout.workout_widget_wide),
    SQUARE(3, R.layout.workout_widget_square),
    TALL(4, R.layout.workout_widget_tall),
}

// Launcher grids vary; classify using the available dp, not hard-coded cells.
internal fun widgetFormat(width: Int, height: Int): WidgetFormat = when {
    height < 110 || width < 105 -> WidgetFormat.LEGACY
    width < 220 -> WidgetFormat.SMALL
    height >= 340 -> WidgetFormat.TALL
    height >= 230 -> WidgetFormat.SQUARE
    else -> WidgetFormat.WIDE
}
