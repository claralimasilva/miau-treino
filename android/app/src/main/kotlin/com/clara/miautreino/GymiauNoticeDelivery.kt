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

// Shared display and deduplication for the push service and foreground inbox.

internal object GymiauNoticeDelivery {
    private const val CHANNEL = "gymiau_activity"
    private const val PREFS = "miau_gymiau_notice_delivery"
    private const val TAG_PREFIX = "gymiau.notice."
    private const val TAP_REQUEST = 49301
    private const val NOTICE_ID = 49302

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
    fun publish(context: Context, raw: List<*>): List<String> {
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
                manager.notify(TAG_PREFIX + notice.id, NOTICE_ID, notification(context, notice))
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

    private fun notification(context: Context, notice: GymiauNoticePolicy.Notice): Notification {
        val openApp = Intent(context, MainActivity::class.java)
            .setAction(Intent.ACTION_MAIN)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_ACTIVITY_SINGLE_TOP)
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
        if (reset) context.getSharedPreferences(PREFS, Context.MODE_PRIVATE).edit().clear().apply()
    }
}
