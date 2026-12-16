package com.clara.miautreino

import org.junit.Assert.assertEquals
import org.junit.Test

class WidgetFormatTest {
    @Test fun sizesFollowAvailableSpace() {
        assertEquals(WidgetFormat.LEGACY, widgetFormat(140, 72))
        assertEquals(WidgetFormat.SMALL, widgetFormat(140, 140))
        assertEquals(WidgetFormat.WIDE, widgetFormat(250, 140))
        assertEquals(WidgetFormat.SQUARE, widgetFormat(250, 260))
        assertEquals(WidgetFormat.TALL, widgetFormat(250, 360))
        assertEquals(WidgetFormat.SMALL, widgetFormat(180, 360))
    }
}
