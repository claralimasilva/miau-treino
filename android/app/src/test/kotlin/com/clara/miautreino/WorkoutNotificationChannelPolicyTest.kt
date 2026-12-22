package com.clara.miautreino

import android.app.NotificationManager
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WorkoutNotificationChannelPolicyTest {
    @Test
    fun progressIsQuietWithoutOverridingOptOut() {
        val expected = mapOf(
            null to NotificationManager.IMPORTANCE_LOW,
            NotificationManager.IMPORTANCE_NONE to NotificationManager.IMPORTANCE_NONE,
            NotificationManager.IMPORTANCE_MIN to NotificationManager.IMPORTANCE_MIN,
            NotificationManager.IMPORTANCE_LOW to NotificationManager.IMPORTANCE_LOW,
            NotificationManager.IMPORTANCE_DEFAULT to NotificationManager.IMPORTANCE_LOW,
            NotificationManager.IMPORTANCE_HIGH to NotificationManager.IMPORTANCE_LOW,
        )
        expected.forEach { (before, after) ->
            assertEquals(after, WorkoutNotificationChannelPolicy.progressImportance(before))
        }
    }

    @Test
    fun onlyUntouchedDefaultRestAlertMayUpgrade() {
        val default = NotificationManager.IMPORTANCE_DEFAULT
        assertTrue(WorkoutNotificationChannelPolicy.canUpgradeRest(default, true, false, true, false))
        assertFalse(WorkoutNotificationChannelPolicy.canUpgradeRest(default, false, false, true, false))
        assertFalse(WorkoutNotificationChannelPolicy.canUpgradeRest(default, true, true, true, false))
        assertFalse(WorkoutNotificationChannelPolicy.canUpgradeRest(default, true, false, false, false))
        assertFalse(WorkoutNotificationChannelPolicy.canUpgradeRest(default, true, false, true, true))
        for (level in listOf(NotificationManager.IMPORTANCE_NONE, NotificationManager.IMPORTANCE_MIN, NotificationManager.IMPORTANCE_LOW, NotificationManager.IMPORTANCE_HIGH)) {
            assertFalse(WorkoutNotificationChannelPolicy.canUpgradeRest(level, true, false, true, false))
        }
    }
}
