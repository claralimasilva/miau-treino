package com.clara.miautreino

import android.app.NotificationManager

internal object WorkoutNotificationChannelPolicy {
    fun progressImportance(previous: Int?): Int = when (previous) {
        NotificationManager.IMPORTANCE_NONE -> NotificationManager.IMPORTANCE_NONE
        NotificationManager.IMPORTANCE_MIN -> NotificationManager.IMPORTANCE_MIN
        else -> NotificationManager.IMPORTANCE_LOW
    }

    // Only raise the prior default alert where Android can establish that
    // the user did not change the importance or select a different sound.
    fun canUpgradeRest(
        previous: Int,
        canInspectImportance: Boolean,
        userSetImportance: Boolean,
        originalSound: Boolean,
        userSetSound: Boolean,
    ): Boolean = previous == NotificationManager.IMPORTANCE_DEFAULT &&
        canInspectImportance && !userSetImportance && originalSound && !userSetSound
}
