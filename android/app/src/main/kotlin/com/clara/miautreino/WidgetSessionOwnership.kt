package com.clara.miautreino

internal enum class WidgetCommandResult { APPLIED, BLOCKED, STALE, FAILED }

/** Access is confined to Android's main thread. A pause is not a handoff. */
internal class WidgetSessionOwnership {
    private var engineAttached = false
    private var foreground = false
    private var yielded = false

    fun attach() { engineAttached = true; foreground = true; yielded = false }
    fun detach() { engineAttached = false; foreground = false; yielded = false }
    fun resume() { foreground = true; yielded = false }
    fun pause() { foreground = false; yielded = false }
    fun yieldSession(): Boolean {
        if (!engineAttached || foreground) return false
        yielded = true
        return true
    }
    fun canWrite(): Boolean = !engineAttached || (!foreground && yielded)
}
