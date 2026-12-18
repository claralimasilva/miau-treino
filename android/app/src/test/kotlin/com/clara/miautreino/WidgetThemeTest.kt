package com.clara.miautreino

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Test

class WidgetThemeTest {
    @Test fun forcedModeUsesOneVariantRegardlessOfDayNight() {
        for ((palette, pair) in widgetThemeTokens) {
            for (modern in listOf(false, true)) {
                assertEquals(
                    WidgetResolvedTheme(pair.light, pair.light, pair.light.surfaces),
                    resolveWidgetTheme(palette, "light", true, modern),
                )
                assertEquals(
                    WidgetResolvedTheme(pair.dark, pair.dark, pair.dark.surfaces),
                    resolveWidgetTheme(palette, "dark", false, modern),
                )
            }
        }
    }

    @Test fun systemRoutesAllRolesTogetherOrFallsBackToNativeMode() {
        val pair = widgetThemeTokens.getValue("lavender")
        assertNotEquals(pair.light.ink, pair.dark.ink)
        assertEquals(
            WidgetResolvedTheme(pair.light, pair.dark, pair.systemSurfaces),
            resolveWidgetTheme("lavender", "system", false, true),
        )
        assertEquals(
            WidgetResolvedTheme(pair.dark, pair.dark, pair.dark.surfaces),
            resolveWidgetTheme("lavender", "system", true, false),
        )
    }

    @Test fun fallbackMatchesFlutterDefaultsAndRetainsSixAppPalettes() {
        assertEquals(setOf("original", "neutral", "lavender", "matcha", "peach", "sky"),
            widgetThemeTokens.keys)
        assertEquals(resolveWidgetTheme("original", "system", true, true),
            resolveWidgetTheme(null, null, true, true))
        assertEquals(resolveWidgetTheme("original", "system", true, false),
            resolveWidgetTheme("broken", "broken", true, false))
    }
}
