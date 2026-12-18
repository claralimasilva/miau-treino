package com.clara.miautreino

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WidgetLayoutContentTest {
    @Test fun currentSeriesIsNotAnExerciseCount() {
        assertEquals("Série 2 de 3", widgetSeriesLabel(3, 1, "3 × 20 s · 90s de descanso", false))
        assertEquals("Série 2 de 3 · 20 s", widgetSeriesLabel(3, 1, "3 × 20 s · 90s de descanso", true))
        assertEquals("Série 1 de 1 · 12 reps", widgetSeriesLabel(1, 0, "1 × 12 · 30 kg", true))
        assertEquals("● ● ○", widgetSeriesMarks(3, 1))
    }

    @Test fun restAndSecondaryActionFitRemainExplicit() {
        assertEquals("A seguir: Remada sentada", widgetRestHint("Próximo: Remada sentada"))
        assertEquals("A seguir: série 2", widgetRestHint("Próxima: série 2"))
        assertEquals("Fim do treino", widgetRestHint("Fim do treino"))
        assertFalse(widgetFitsSecondaryActions(WidgetFormat.SMALL, 120, 120))
        assertFalse(widgetFitsSecondaryActions(WidgetFormat.WIDE, 180, 120))
        assertTrue(widgetFitsSecondaryActions(WidgetFormat.WIDE, 245, 125))
        assertTrue(widgetFitsSecondaryActions(WidgetFormat.TALL, 245, 340))
    }
}
