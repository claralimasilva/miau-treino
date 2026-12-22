package com.clara.miautreino

import android.Manifest
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import java.util.UUID
import android.net.Uri

// Shared display and deduplication for the push service and foreground inbox.

internal object GymiauNoticeDelivery {
    private const val CHANNEL = "gymiau_activity"
    private const val PREFS = "miau_gymiau_notice_delivery"
    private const val TAG_PREFIX = "gymiau.notice."
    private const val TAP_REQUEST = 49301
    private const val NOTICE_ID = 49302
    const val OPEN_NOTICE = "com.clara.miautreino.OPEN_GYMCATS_NOTICE"
    private const val TICKET_PREFIX = "tap:"
    private const val TICKET_TTL_MS = 86400000L

    private fun manager(context: Context) = context.getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager

    // Update an existing channel in place so installed users keep their channel preferences.
    fun refreshChannelName(context: Context) {
        val manager = manager(context)
        val channel = manager.getNotificationChannel(CHANNEL) ?: return
        if (channel.name == GymiauNoticePolicy.PUBLIC_TITLE) return
        channel.name = GymiauNoticePolicy.PUBLIC_TITLE
        manager.createNotificationChannel(channel)
    }

    fun enabledBySystem(context: Context): Boolean {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            context.checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) return false
        val manager = manager(context)
        return manager.areNotificationsEnabled() &&
            manager.getNotificationChannel(CHANNEL)?.importance != NotificationManager.IMPORTANCE_NONE
    }

    @Synchronized
    fun publish(context: Context, raw: List<*>, owner: String? = null): List<String> {
        if (!enabledBySystem(context)) return emptyList()
        val manager = manager(context)
        // minSdk is 26. Create this channel only when the opted-in client publishes.
        manager.createNotificationChannel(
            NotificationChannel(CHANNEL, GymiauNoticePolicy.PUBLIC_TITLE, NotificationManager.IMPORTANCE_DEFAULT).apply {
                description = "Comentários, reações e novas publicações dos seus grupos."
                lockscreenVisibility = Notification.VISIBILITY_PRIVATE
            },
        )
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val previous = prefs.getString("seen", "").orEmpty().split(',').filter { it.isNotEmpty() }
        val seen = previous.toMutableSet()
        val acknowledged = linkedSetOf<String>()
        val delivered = mutableListOf<String>()
        for (item in raw.take(GymiauNoticePolicy.MAX_ITEMS)) {
            val notice = GymiauNoticePolicy.parse(item as? Map<*, *> ?: continue) ?: continue
            if (notice.id in seen) {
                acknowledged.add(notice.id)
                continue
            }
            try {
                manager.notify(TAG_PREFIX + notice.id, NOTICE_ID, notification(context, notice, owner))
                seen.add(notice.id)
                delivered.add(notice.id)
                acknowledged.add(notice.id)
            } catch (_: SecurityException) {
                // Android may revoke permission between checking and displaying.
                break
            }
        }
        if (delivered.isNotEmpty()) {
            prefs.edit().putString("seen", GymiauNoticePolicy.remember(previous, delivered).joinToString(",")).apply()
        }
        return acknowledged.toList()
    }

    /** Ticket is private, bounded, single-use, and contains no group or post ID. */
    @Synchronized
    fun consumeTap(context: Context, incoming: Intent?): Map<String, String>? {
        if (incoming == null || incoming.action != OPEN_NOTICE) return null
        val ticket = incoming.data?.takeIf { it.scheme == "miau-gymcats-notice" }?.schemeSpecificPart
        if (!GymiauPushDevice.isUuid(ticket)) return null
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        val key = TICKET_PREFIX + ticket
        val value = prefs.getString(key, null) ?: return null
        if (!prefs.edit().remove(key).commit()) return null
        val parts = value.split('|')
        if (parts.size != 3 || !GymiauPushDevice.isUuid(parts[0]) ||
            !GymiauPushDevice.isUuid(parts[1]) ||
            (parts[2].toLongOrNull() ?: 0L) <= System.currentTimeMillis()) return null
        return mapOf("owner" to parts[0], "notice" to parts[1])
    }

    private fun notification(context: Context, notice: GymiauNoticePolicy.Notice, owner: String?): Notification {
        val openApp = Intent(context, MainActivity::class.java)
            .setAction(Intent.ACTION_MAIN)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
        if (GymiauPushDevice.isUuid(owner)) {
            val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
            val now = System.currentTimeMillis()
            val entries = prefs.all.entries.filter { it.key.startsWith(TICKET_PREFIX) }
            val editor = prefs.edit()
            entries.filter { ((it.value as? String)?.substringAfterLast('|')?.toLongOrNull() ?: 0L) <= now }
                .forEach { editor.remove(it.key) }
            entries.sortedByDescending { (it.value as? String)?.substringAfterLast('|')?.toLongOrNull() ?: 0L }
                .drop(159).forEach { editor.remove(it.key) }
            val ticket = UUID.randomUUID().toString()
            if (editor.putString(TICKET_PREFIX + ticket, "$owner|${notice.id}|${now + TICKET_TTL_MS}").commit()) {
                openApp.action = OPEN_NOTICE
                openApp.data = Uri.parse("miau-gymcats-notice:$ticket")
            }
        }
        val tap = PendingIntent.getActivity(context, TAP_REQUEST, openApp, PendingIntent.FLAG_IMMUTABLE)
        val publicVersion = Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(GymiauNoticePolicy.PUBLIC_TITLE)
            .setContentText(GymiauNoticePolicy.PUBLIC_TEXT)
            .setContentIntent(tap)
            .setVisibility(Notification.VISIBILITY_PUBLIC)
            .build()
        return Notification.Builder(context, CHANNEL)
            .setSmallIcon(R.drawable.ic_notification)
            .setContentTitle(notice.title)
            .setContentText(notice.text)
            .setStyle(Notification.BigTextStyle().bigText(notice.text))
            .setCategory(Notification.CATEGORY_SOCIAL)
            .setVisibility(Notification.VISIBILITY_PRIVATE)
            .setPublicVersion(publicVersion)
            .setContentIntent(tap)
            .setAutoCancel(true)
            .setOnlyAlertOnce(true)
            .build()
    }

    @Synchronized
    fun clear(context: Context, reset: Boolean = false) {
        val manager = manager(context)
        for (notice in manager.activeNotifications) {
            if (notice.tag?.startsWith(TAG_PREFIX) == true) {
                manager.cancel(notice.tag, notice.id)
            }
        }
        val prefs = context.getSharedPreferences(PREFS, Context.MODE_PRIVATE)
        if (reset) prefs.edit().clear().apply() else {
            val edit = prefs.edit()
            prefs.all.keys.filter { it.startsWith(TICKET_PREFIX) }.forEach { edit.remove(it) }
            edit.apply()
        }
    }
}
