package com.clara.miautreino

import android.content.Context
import com.google.firebase.FirebaseApp
import com.google.firebase.messaging.FirebaseMessaging
import com.google.firebase.messaging.FirebaseMessagingService
import com.google.firebase.messaging.RemoteMessage
import io.flutter.plugin.common.MethodChannel
import java.util.UUID

class GymiauPushService : FirebaseMessagingService() {
    override fun onMessageReceived(message: RemoteMessage) {
        val data = message.data
        val prefs = GymiauPushDevice.preferences(this)
        if (data["type"] != "gymiau_notice" ||
            data["recipient"] != prefs.getString("user", null) ||
            data["device"] != prefs.getString("device", null) ||
            !GymiauPushDevice.isUuid(data["recipient"]) ||
            !GymiauPushDevice.isUuid(data["device"]) ||
            !GymiauPushDevice.isUuid(data["event"])
        ) return
        val currentTime = System.currentTimeMillis() / 1000
        val expires = data["expires"]?.toLongOrNull() ?: return
        if (expires <= currentTime || expires > currentTime + 900) return
        val kind = data["kind"]
        if (kind !in setOf("comment", "reaction", "post")) return
        // No private text is obtained from FCM; the signed-in inbox shows details.
        GymiauNoticeDelivery.publish(this, listOf(mapOf("id" to data["event"], "kind" to kind)), data["recipient"])
    }
}

internal object GymiauPushDevice {
    private val uuid = Regex("^[a-f0-9]{8}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{4}-[a-f0-9]{12}$")

    fun isUuid(value: String?) = value != null && uuid.matches(value)

    fun preferences(context: Context) =
        context.getSharedPreferences("gymiau_fcm_binding_v1", Context.MODE_PRIVATE)

    fun prepare(context: Context, user: String?, result: MethodChannel.Result) {
        if (!isUuid(user) || !GymiauNoticeDelivery.enabledBySystem(context) ||
            FirebaseApp.getApps(context).none { it.name == FirebaseApp.DEFAULT_APP_NAME }
        ) {
            result.success(null)
            return
        }
        val prefs = preferences(context)
        val previousUser = prefs.getString("user", null)
        val previousDevice = prefs.getString("device", null)
        if (previousUser != null && previousUser != user) {
            clear(context)
            result.success(null)
            return
        }
        val device = previousDevice ?: UUID.randomUUID().toString()
        if (previousDevice == null) prefs.edit().putString("device", device).apply()
        FirebaseMessaging.getInstance().token.addOnCompleteListener { task ->
            val token = if (task.isSuccessful) task.result else null
            if (token == null || prefs.getString("device", null) != device) result.success(null)
            else result.success(mapOf("device" to device, "token" to token))
        }
    }

    fun activate(context: Context, user: String?, device: String?): Boolean {
        if (!isUuid(user) || !isUuid(device)) return false
        val prefs = preferences(context)
        if (device != prefs.getString("device", null)) return false
        val previous = prefs.getString("user", null)
        if (previous != null && previous != user) return false
        prefs.edit().putString("user", user).apply()
        return true
    }

    fun clear(context: Context) {
        val prefs = preferences(context)
        val hadDevice = prefs.contains("device")
        prefs.edit().clear().apply()
        if (hadDevice && FirebaseApp.getApps(context).any { it.name == FirebaseApp.DEFAULT_APP_NAME }) {
            FirebaseMessaging.getInstance().deleteToken()
        }
    }
}
