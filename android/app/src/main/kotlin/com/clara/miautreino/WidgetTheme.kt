package com.clara.miautreino

internal data class WidgetSurfaces(
    val panel: Int,
    val card: Int,
    val row: Int,
    val control: Int,
    val action: Int,
)

internal data class WidgetTheme(
    val ink: Int,
    val muted: Int,
    val accent: Int,
    val onAccent: Int,
    val controlInk: Int,
    val surfaces: WidgetSurfaces,
)

internal data class WidgetThemePair(
    val light: WidgetTheme,
    val dark: WidgetTheme,
    val systemSurfaces: WidgetSurfaces,
)

internal data class WidgetResolvedTheme(
    val light: WidgetTheme,
    val dark: WidgetTheme,
    val surfaces: WidgetSurfaces,
)

internal fun resolveWidgetTheme(
    palette: String?,
    mode: String?,
    systemDark: Boolean,
    launcherSupportsNightRouting: Boolean,
): WidgetResolvedTheme {
    // Ignore the old home-widget-only neutral boolean. The app palette is now
    // authoritative; missing/unknown values follow the same defaults as Flutter.
    val pair = palette?.let(widgetThemeTokens::get) ?: widgetThemeTokens.getValue("original")
    if (mode != "light" && mode != "dark" && launcherSupportsNightRouting) {
        return WidgetResolvedTheme(pair.light, pair.dark, pair.systemSurfaces)
    }
    val dark = when (mode) {
        "light" -> false
        "dark" -> true
        else -> systemDark
    }
    val theme = if (dark) pair.dark else pair.light
    return WidgetResolvedTheme(theme, theme, theme.surfaces)
}
