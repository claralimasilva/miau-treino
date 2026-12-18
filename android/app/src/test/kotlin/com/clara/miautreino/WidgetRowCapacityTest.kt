package com.clara.miautreino

import org.junit.Assert.assertEquals
import org.junit.Test

class WidgetRowCapacityTest {
    @Test fun smallerSizesKeepPrimaryCard() {
        assertEquals(1, widgetRowCapacity(WidgetFormat.SMALL, 120, 1f))
        assertEquals(1, widgetRowCapacity(WidgetFormat.WIDE, 112, 1f))
        assertEquals(1, widgetRowCapacity(WidgetFormat.WIDE, 190, 1f))
        assertEquals(2, widgetRowCapacity(WidgetFormat.SQUARE, 230, 1f))
        assertEquals(3, widgetRowCapacity(WidgetFormat.SQUARE, 280, 1f))
        assertEquals(4, widgetRowCapacity(WidgetFormat.TALL, 350, 1f))
    }
    @Test fun enlargedFontReducesSecondaryRows() {
        assertEquals(1, widgetRowCapacity(WidgetFormat.SQUARE, 230, 1.6f))
        assertEquals(2, widgetRowCapacity(WidgetFormat.TALL, 350, 1.5f))
        assertEquals(1, widgetRowCapacity(WidgetFormat.TALL, 350, 2f))
    }
}
