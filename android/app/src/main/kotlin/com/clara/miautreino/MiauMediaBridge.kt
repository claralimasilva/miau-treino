package com.clara.miautreino

import android.app.Activity
import android.content.ComponentName
import android.content.Intent
import android.content.pm.PackageManager
import android.graphics.Bitmap
import android.media.MediaMetadata
import android.media.session.MediaController
import android.media.session.MediaSession
import android.media.session.MediaSessionManager
import android.media.session.PlaybackState
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.os.SystemClock
import android.provider.Settings
import android.service.notification.NotificationListenerService
import io.flutter.plugin.common.BinaryMessenger
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream

// This service provides only the Android media-session authorization component.
// It never overrides content callbacks or inspects/enumerates notification contents.
class MiauMediaAccessService : NotificationListenerService() {
    override fun onListenerConnected() {
        super.onListenerConnected()
        connected = true
        changed?.invoke()
    }

    override fun onListenerDisconnected() {
        connected = false
        changed?.invoke()
        super.onListenerDisconnected()
    }

    override fun onDestroy() {
        connected = false
        changed?.invoke()
        super.onDestroy()
    }

    companion object {
        internal var connected = false
            private set
        internal var changed: (() -> Unit)? = null
    }
}

internal object MiauMediaPolicy {
    fun playing(state: Int?, wasPlaying: Boolean): Boolean =
        state == PlaybackState.STATE_PLAYING ||
            (wasPlaying && (state == PlaybackState.STATE_BUFFERING ||
                state == PlaybackState.STATE_CONNECTING))

    fun actions(flags: Long): List<String> = buildList {
        if (flags and (PlaybackState.ACTION_PLAY or PlaybackState.ACTION_PLAY_PAUSE) != 0L) add("play")
        if (flags and (PlaybackState.ACTION_PAUSE or PlaybackState.ACTION_PLAY_PAUSE) != 0L) add("pause")
        if (flags and PlaybackState.ACTION_SKIP_TO_PREVIOUS != 0L) add("previous")
        if (flags and PlaybackState.ACTION_SKIP_TO_NEXT != 0L) add("next")
        if (flags and PlaybackState.ACTION_SEEK_TO != 0L) add("seek")
    }
}

internal class MiauMediaBridge(private val activity: Activity, messenger: BinaryMessenger) :
    EventChannel.StreamHandler {

    private val methods = MethodChannel(messenger, "miau_treino/media_controls")
    private val events = EventChannel(messenger, "miau_treino/media_state")
    private val handler = Handler(Looper.getMainLooper())
    private val component = ComponentName(activity, MiauMediaAccessService::class.java)
    private val manager = activity.getSystemService(Activity.MEDIA_SESSION_SERVICE) as? MediaSessionManager
    private var sink: EventChannel.EventSink? = null
    private var registered = false
    private var sequence = 0L
    private var selected: String? = null
    private var displayed: String? = null
    private val entries = linkedMapOf<MediaSession.Token, Entry>()
    private val managerCallback = MediaSessionManager.OnActiveSessionsChangedListener {
        refresh()
    }
    private val connectionChanged: () -> Unit = { handler.post { refresh() }; Unit }

    private inner class Entry(val controller: MediaController, val id: String) {
        var playing = false
        val app = controller.packageName
        val label = try {
            val pm = activity.packageManager
            pm.getApplicationLabel(pm.getApplicationInfo(app, 0)).toString()
        } catch (_: PackageManager.NameNotFoundException) {
            when (app) {
                "com.spotify.music" -> "Spotify"
                "com.google.android.apps.youtube.music" -> "YouTube Music"
                "deezer.android.app" -> "Deezer"
                "com.apple.android.music" -> "Apple Music"
                else -> app
            }
        } catch (_: SecurityException) {
            app
        }
        var bitmap: Bitmap? = null
        var bytes: ByteArray? = null
        val callback = object : MediaController.Callback() {
            override fun onMetadataChanged(metadata: MediaMetadata?) = emit()
            override fun onPlaybackStateChanged(state: PlaybackState?) = emit()
            override fun onSessionDestroyed() {
                remove(controller.sessionToken)
                emit()
            }
        }

        fun art(metadata: MediaMetadata?): ByteArray? {
            val image = metadata?.getBitmap(MediaMetadata.METADATA_KEY_DISPLAY_ICON)
                ?: metadata?.getBitmap(MediaMetadata.METADATA_KEY_ART)
                ?: metadata?.getBitmap(MediaMetadata.METADATA_KEY_ALBUM_ART)
            if (bitmap !== image) {
                bitmap = image
                bytes = image?.let {
                    try {
                        val ratio = minOf(1.0, 128.0 / maxOf(it.width, it.height))
                        val thumb = Bitmap.createScaledBitmap(
                            it, (it.width * ratio).toInt().coerceAtLeast(1),
                            (it.height * ratio).toInt().coerceAtLeast(1), true
                        )
                        ByteArrayOutputStream().use { stream ->
                            if (thumb.compress(Bitmap.CompressFormat.JPEG, 82, stream)) stream.toByteArray()
                            else null
                        }
                    } catch (_: RuntimeException) {
                        null
                    }
                }
            }
            return bytes
        }
    }

    init {
        events.setStreamHandler(this)
        methods.setMethodCallHandler { call, result ->
            val id = call.argument<String>("id") ?: call.argument<String>("sessionId")
            when (call.method) {
                "hasAccess" -> result.success(hasAccess())
                "openAccessSettings" -> result.success(openSettings())
                "openAppDetailsSettings" -> result.success(openAppDetailsSettings())
                "selectSession" -> result.success(selectSession(id))
                "command" -> result.success(command(
                    id, call.argument<String>("action"), call.argument<Number>("positionMs")?.toLong()
                ))
                else -> result.notImplemented()
            }
        }
    }

    private fun hasAccess(): Boolean = try {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1) {
            (activity.getSystemService(Activity.NOTIFICATION_SERVICE) as android.app.NotificationManager)
                .isNotificationListenerAccessGranted(component)
        } else {
            // Prior Android versions don't offer a public component-specific accessor.
            Settings.Secure.getString(activity.contentResolver, "enabled_notification_listeners")
                ?.split(':')?.any { ComponentName.unflattenFromString(it) == component } == true
        }
    } catch (_: RuntimeException) {
        false
    }

    private fun openSettings(): Boolean = try {
        activity.startActivity(Intent(Settings.ACTION_NOTIFICATION_LISTENER_SETTINGS))
        true
    } catch (_: RuntimeException) {
        false
    }

    private fun openAppDetailsSettings(): Boolean = try {
        activity.startActivity(Intent(
            Settings.ACTION_APPLICATION_DETAILS_SETTINGS,
            Uri.fromParts("package", activity.packageName, null)
        ))
        true
    } catch (_: RuntimeException) {
        false
    }

    override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
        sink = events
        MiauMediaAccessService.changed = connectionChanged
        refresh()
    }

    override fun onCancel(arguments: Any?) {
        sink = null
        if (MiauMediaAccessService.changed === connectionChanged) MiauMediaAccessService.changed = null
        stop()
    }

    fun dispose() {
        onCancel(null)
        events.setStreamHandler(null)
        methods.setMethodCallHandler(null)
    }

    fun refresh() {
        if (sink == null) return
        val source = manager
        if (source == null || !hasAccess() || !MiauMediaAccessService.connected) {
            stop()
            emitEmpty()
            return
        }
        try {
            if (!registered) {
                source.addOnActiveSessionsChangedListener(managerCallback, component, handler)
                registered = true
            }
            val controllers = source.getActiveSessions(component)
            val tokens = controllers.mapTo(hashSetOf()) { it.sessionToken }
            entries.keys.filterNot { it in tokens }.forEach(::remove)
            for (controller in controllers) {
                if (controller.sessionToken in entries) continue
                val entry = Entry(controller, (++sequence).toString())
                controller.registerCallback(entry.callback, handler)
                entries[controller.sessionToken] = entry
            }
            emit()
        } catch (_: RuntimeException) {
            stop()
            emitEmpty()
        }
    }

    private fun remove(token: MediaSession.Token) {
        entries.remove(token)?.let {
            if (selected == it.id) selected = null
            runCatching { it.controller.unregisterCallback(it.callback) }
        }
    }

    private fun stop() {
        if (registered) runCatching { manager?.removeOnActiveSessionsChangedListener(managerCallback) }
        registered = false
        entries.keys.toList().forEach(::remove)
        selected = null
        displayed = null
    }

    private fun emitEmpty(sessions: List<Map<String, Any?>> = emptyList()) {
        displayed = null
        sink?.success(mapOf(
            "hasAccess" to hasAccess(), "playing" to false,
            "actions" to emptyList<String>(), "sessions" to sessions
        ))
    }

    private fun title(metadata: MediaMetadata?): String? =
        metadata?.getString(MediaMetadata.METADATA_KEY_DISPLAY_TITLE)
            ?: metadata?.getString(MediaMetadata.METADATA_KEY_TITLE)

    private fun emit() {
        val target = sink ?: return
        if (!hasAccess() || !MiauMediaAccessService.connected) {
            stop()
            emitEmpty()
            return
        }
        try {
            val states = entries.values.associateWith { entry ->
                entry.controller.playbackState.also {
                    entry.playing = MiauMediaPolicy.playing(it?.state, entry.playing)
                }
            }
            val sessions = entries.values.map { entry ->
                mapOf("id" to entry.id, "app" to entry.app, "appLabel" to entry.label,
                    "title" to title(entry.controller.metadata), "playing" to entry.playing)
            }
            val entry = entries.values.firstOrNull { it.id == selected && it.playing }
                ?: entries.values.firstOrNull { it.playing }
                ?: entries.values.firstOrNull { it.id == selected }
                ?: entries.values.firstOrNull { it.id == displayed }
                ?: entries.values.firstOrNull()
            if (entry == null) {
                emitEmpty(sessions)
                return
            }
            displayed = entry.id
            val metadata = entry.controller.metadata
            val state = states[entry]
            val duration = metadata?.getLong(MediaMetadata.METADATA_KEY_DURATION)?.takeIf { it > 0 }
            val position = state?.position?.takeIf { it >= 0 }?.let { base ->
                val elapsed = if (state.state == PlaybackState.STATE_PLAYING && state.lastPositionUpdateTime > 0)
                    (SystemClock.elapsedRealtime() - state.lastPositionUpdateTime).coerceAtLeast(0)
                else 0L
                (base + (elapsed * state.playbackSpeed).toLong()).coerceIn(0L, duration ?: Long.MAX_VALUE)
            }
            target.success(mapOf(
                "hasAccess" to true, "playing" to entry.playing, "id" to entry.id,
                "playback" to when (state?.state) {
                    PlaybackState.STATE_PLAYING -> "playing"
                    PlaybackState.STATE_PAUSED -> "paused"
                    PlaybackState.STATE_STOPPED, PlaybackState.STATE_ERROR -> "stopped"
                    else -> "transition"
                },
                "title" to title(metadata),
                "artist" to (metadata?.getString(MediaMetadata.METADATA_KEY_DISPLAY_SUBTITLE)
                    ?: metadata?.getString(MediaMetadata.METADATA_KEY_ARTIST)),
                "app" to entry.app, "appLabel" to entry.label,
                "artwork" to if (entry.playing || state?.state == PlaybackState.STATE_PAUSED) entry.art(metadata) else null,
                "positionMs" to position, "durationMs" to duration,
                "actions" to MiauMediaPolicy.actions(state?.actions ?: 0L), "sessions" to sessions
            ))
        } catch (_: RuntimeException) {
            stop()
            emitEmpty()
        }
    }

    private fun selectSession(id: String?): Boolean {
        if (sink == null || !hasAccess() || !MiauMediaAccessService.connected ||
            id == null || entries.values.none { it.id == id }) return false
        selected = id
        emit()
        return true
    }

    private fun command(id: String?, action: String?, position: Long?): Boolean {
        if (sink == null || !hasAccess() || !MiauMediaAccessService.connected || id != displayed) return false
        val entry = entries.values.firstOrNull { it.id == id } ?: return false
        return try {
            val state = entry.controller.playbackState ?: return false
            if (action !in MiauMediaPolicy.actions(state.actions)) return false
            val controls = entry.controller.transportControls
            when (action) {
                "play" -> controls.play()
                "pause" -> controls.pause()
                "previous" -> controls.skipToPrevious()
                "next" -> controls.skipToNext()
                "seek" -> {
                    if (position == null || position < 0) return false
                    val duration = entry.controller.metadata
                        ?.getLong(MediaMetadata.METADATA_KEY_DURATION)?.takeIf { it > 0 }
                    controls.seekTo(position.coerceAtMost(duration ?: Long.MAX_VALUE))
                }
                else -> return false
            }
            true
        } catch (_: RuntimeException) {
            false
        }
    }
}
