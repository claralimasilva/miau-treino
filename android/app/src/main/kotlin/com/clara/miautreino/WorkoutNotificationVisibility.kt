package com.clara.miautreino

/** MainActivity visibility, not focus. Receiver-only processes default to background. */
internal object WorkoutNotificationVisibility {
    @Volatile var isVisible = false
        private set

    fun started() {
        isVisible = true
    }

    /** Returns true if it actually left the screen. Rotation remains visible. */
    fun stopped(changingConfigurations: Boolean): Boolean {
        if (changingConfigurations) return false
        isVisible = false
        return true
    }
}
