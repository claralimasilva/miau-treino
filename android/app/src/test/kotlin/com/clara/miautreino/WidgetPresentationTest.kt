package com.clara.miautreino

import org.junit.Assert.assertEquals
import org.junit.Test

class WidgetPresentationTest {
    @Test fun activePrimaryNeverFollowsPagination() {
        val first = widgetPresentation(7, 3, 0, 4, true)
        val second = widgetPresentation(7, 3, 1, 4, true)
        assertEquals(3, first.primary)
        assertEquals(3, second.primary)
        assertEquals(listOf(4, 5, 6), first.secondary)
        assertEquals(listOf(0, 1, 2), second.secondary)
        assertEquals(2, second.pageCount)
    }

    @Test fun compactActiveKeepsCurrentAndHasNoPaging() {
        val result = widgetPresentation(7, 4, 10, 1, true)
        assertEquals(4, result.primary)
        assertEquals(emptyList<Int>(), result.secondary)
        assertEquals(1, result.pageCount)
    }

    @Test fun previewUsesPagesWithoutCreatingSession() {
        val result = widgetPresentation(5, 0, 2, 2, false)
        assertEquals(4, result.primary)
        assertEquals(emptyList<Int>(), result.secondary)
        assertEquals(3, result.pageCount)
    }

    @Test fun emptyAndOutOfRangeAreSafe() {
        assertEquals(null, widgetPresentation(0, 3, 4, 4, true).primary)
        assertEquals(2, widgetPresentation(3, 99, 0, 2, true).primary)
    }
}
