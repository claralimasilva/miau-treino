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

// Budget for the primary card first; secondary rows disappear rather than clip controls.
internal fun widgetRowCapacity(format: WidgetFormat, height: Int, fontScale: Float): Int {
    val space = (height / fontScale.coerceAtLeast(1f)).toInt()
    return when (format) {
        WidgetFormat.LEGACY, WidgetFormat.SMALL -> 1
        WidgetFormat.WIDE -> if (space >= 180) 2 else 1
        WidgetFormat.SQUARE -> if (space >= 275) 3 else if (space >= 215) 2 else 1
        WidgetFormat.TALL -> if (space >= 350) 4 else if (space >= 275) 3 else if (space >= 215) 2 else 1
    }
}
