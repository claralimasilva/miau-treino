package com.clara.miautreino

import org.junit.After
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WorkoutNotificationVisibilityTest {
    @After
    fun cleanup() {
        WorkoutNotificationVisibility.stopped(false)
    }

    @Test
    fun visibleOnlyUntilActuallyStopped() {
        WorkoutNotificationVisibility.started()
        assertTrue(WorkoutNotificationVisibility.isVisible)
        assertFalse(WorkoutNotificationVisibility.stopped(true))
        assertTrue(WorkoutNotificationVisibility.isVisible)
        WorkoutNotificationVisibility.started()
        assertTrue(WorkoutNotificationVisibility.stopped(false))
        assertFalse(WorkoutNotificationVisibility.isVisible)
        WorkoutNotificationVisibility.started()
        assertTrue(WorkoutNotificationVisibility.isVisible)
    }

    @Test
    fun receiverWithoutVisibleActivityIsBackground() {
        WorkoutNotificationVisibility.stopped(false)
        assertFalse(WorkoutNotificationVisibility.isVisible)
    }
}
