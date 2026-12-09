package com.clara.miautreino

import android.Manifest
import android.app.DownloadManager
import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.widget.Toast
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val backupPicker = BackupDocumentPicker(this)

    @Deprecated("Used by the Android document picker")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        backupPicker.onActivityResult(requestCode, resultCode, data)
    }

    private val notificationChannel = "com.clara.miautreino/workout_notifications"

    private val channelName = "com.clara.miautreino/app_settings"
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var permissionResult: MethodChannel.Result? = null
    private var receiverRegistered = false
    private var activityVisible = false
    private val downloadCompleteReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            if (DownloadManager.ACTION_DOWNLOAD_COMPLETE != intent.action) return
            val completedId = intent.getLongExtra(DownloadManager.EXTRA_DOWNLOAD_ID, -1L)
            val storedId = getSharedPreferences("miau_updates", Context.MODE_PRIVATE)
                .getLong("download_id", -2L)
            if (completedId != storedId) return
            val manager = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
            val query = DownloadManager.Query().setFilterById(completedId)
            manager.query(query).use { cursor ->
                if (!cursor.moveToFirst()) return
                val status = cursor.getInt(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))
                if (status == DownloadManager.STATUS_SUCCESSFUL) {
                    if (activityVisible) {
                        installDownloadedApk(manager, completedId)
                    }
                    // In background, the DownloadManager completion notification
                    // stays available for the person to open the APK and confirm.
                } else {
                    Toast.makeText(this@MainActivity, "O download da atualização falhou.", Toast.LENGTH_LONG).show()
                }
            }
        }
    }

    private var homeWidgetChannel: MethodChannel? = null

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        if (intent.action == WorkoutWidgetProvider.OPEN_TODAY) {
            homeWidgetChannel?.invokeMethod("showToday", null)
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        homeWidgetChannel?.setMethodCallHandler(null)
        homeWidgetChannel = null
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        homeWidgetChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.clara.miautreino/home_widget",
        ).apply {
            setMethodCallHandler { call, result ->
                if (call.method == "refresh") {
                    WorkoutWidgetProvider.refresh(this@MainActivity)
                    result.success(null)
                } else {
                    result.notImplemented()
                }
            }
        }
        backupPicker.bind(flutterEngine.dartExecutor.binaryMessenger)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "miau_treino/app_info")
            .setMethodCallHandler { call, result ->
                if (call.method != "getVersion") {
                    result.notImplemented()
                    return@setMethodCallHandler
                }

                @Suppress("DEPRECATION")
                val packageInfo = packageManager.getPackageInfo(packageName, 0)
                @Suppress("DEPRECATION")
                val buildNumber = packageInfo.versionCode
                result.success(
                    mapOf(
                        "name" to packageInfo.versionName,
                        "build" to buildNumber,
                    ),
                )
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, notificationChannel)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "scheduleRestFinished" -> {
                        val id = call.argument<String>("id")
                        val deadline = call.argument<Number>("deadline")?.toLong()
                        if (id == null || deadline == null) {
                            result.error("invalid_rest", "Descanso inválido.", null)
                        } else {
                            RestAlarm.schedule(this, id, deadline)
                            result.success(null)
                        }
                    }
                    "cancelRestFinished", "deliverRestFinished" -> {
                        val id = call.argument<String>("id")
                        if (id != null) {
                            if (call.method == "cancelRestFinished") RestAlarm.cancel(this, id)
                            else RestAlarm.deliver(this, id)
                        }
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, channelName)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "clearLocalAppData" -> {
                        try {
                            clearLocalAppData()
                            result.success(null)
                        } catch (error: Exception) {
                            result.error("clear_data_failed", error.message, null)
                        }
                    }
                    "supportsWorkoutNotifications" -> result.success(true)
                    "requestNotificationsPermission" -> requestNotificationsPermission(result)
                    "needsRestAlarmPermission" -> result.success(!RestAlarm.canScheduleExactly(this))
                    "openRestAlarmSettings" -> {
                        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S &&
                            !RestAlarm.canScheduleExactly(this)
                        ) {
                            try {
                                startActivity(
                                    Intent(Settings.ACTION_REQUEST_SCHEDULE_EXACT_ALARM)
                                        .setData(Uri.fromParts("package", packageName, null)),
                                )
                            } catch (_: ActivityNotFoundException) {
                                result.error("settings_unavailable", "Configurações indisponíveis.", null)
                                return@setMethodCallHandler
                            }
                        }
                        result.success(null)
                    }
                    "checkForUpdate" -> checkForUpdate(result)
                    "downloadAndInstallUpdate" -> {
                        val downloadUrl = call.argument<String>("url")
                        if (downloadUrl == null || !isTrustedReleaseUrl(downloadUrl)) {
                            result.error("invalid_url", "URL de release inválida.", null)
                        } else {
                            enqueueUpdateDownload(downloadUrl, result)
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        registerDownloadReceiver()
    }

    private fun requestNotificationsPermission(result: MethodChannel.Result) {
        if (Build.VERSION.SDK_INT < 33 ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        ) {
            result.success(true)
            return
        }
        if (permissionResult != null) {
            result.error("permission_in_progress", "Já existe um pedido de permissão.", null)
            return
        }
        permissionResult = result
        requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), REQUEST_NOTIFICATIONS)
    }

    @Deprecated("Deprecated in Android 13; kept for compatibility with FlutterActivity")
    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode == REQUEST_NOTIFICATIONS) {
            permissionResult?.success(
                grantResults.isNotEmpty() && grantResults[0] == PackageManager.PERMISSION_GRANTED
            )
            permissionResult = null
        }
    }

    private fun checkForUpdate(result: MethodChannel.Result) {
        executor.execute {
            var connection: HttpURLConnection? = null
            try {
                connection = URL(LATEST_RELEASE_URL).openConnection() as HttpURLConnection
                connection.connectTimeout = 10000
                connection.readTimeout = 10000
                connection.setRequestProperty("Accept", "application/vnd.github+json")
                connection.setRequestProperty("User-Agent", "Miau-Treino-Android")
                val payload = connection.inputStream.bufferedReader().use { it.readText() }
                val release = JSONObject(payload)
                val tag = release.optString("tag_name")
                val assets = release.optJSONArray("assets")
                var apkUrl: String? = null
                if (assets != null) {
                    for (index in 0 until assets.length()) {
                        val asset = assets.optJSONObject(index) ?: continue
                        if (asset.optString("name") == APK_ASSET_NAME) {
                            apkUrl = asset.optString("browser_download_url")
                            break
                        }
                    }
                }
                if (tag.isBlank() || apkUrl.isNullOrBlank()) throw IllegalStateException("missing_apk")
                val currentVersion = packageManager.getPackageInfo(packageName, 0).versionName ?: "0.0.0"
                val available = compareVersions(tag.removePrefix("v"), currentVersion) > 0
                val response = mapOf(
                    "available" to available,
                    "tag" to tag,
                    "currentVersion" to currentVersion,
                    "downloadUrl" to apkUrl
                )
                mainHandler.post { result.success(response) }
            } catch (error: Exception) {
                val code = if (error.message == "missing_apk") "missing_apk" else "network_error"
                mainHandler.post { result.error(code, error.message ?: "Falha ao consultar GitHub Releases.", null) }
            } finally {
                connection?.disconnect()
            }
        }
    }

    private fun clearLocalAppData() {
        RestAlarm.clear(this)
        val downloads = getSharedPreferences("miau_updates", Context.MODE_PRIVATE)
        val downloadId = downloads.getLong("download_id", -1L)
        if (downloadId > 0) {
            val manager = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
            manager.remove(downloadId)
        }
        downloads.edit().clear().apply()
    }

    private fun enqueueUpdateDownload(downloadUrl: String, result: MethodChannel.Result) {
        try {
            val downloads = getSharedPreferences("miau_updates", Context.MODE_PRIVATE)
            val previousId = downloads.getLong("download_id", -1L)
            val request = DownloadManager.Request(Uri.parse(downloadUrl))
                .setTitle("Miau Treino")
                .setDescription("Baixando atualização")
                .setMimeType("application/vnd.android.package-archive")
                .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                .setAllowedOverMetered(true)
                .setAllowedOverRoaming(false)
                .setDestinationInExternalFilesDir(
                    this,
                    Environment.DIRECTORY_DOWNLOADS,
                    newUpdateDownloadFilename(),
                )
            val manager = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
            val id = manager.enqueue(request)
            downloads.edit().putLong("download_id", id).apply()
            if (previousId > 0 && previousId != id) {
                // The previous ID belongs to this app's update download.
                runCatching { manager.remove(previousId) }
            }
            result.success(true)
        } catch (error: Exception) {
            result.error("download_failed", error.message ?: "Falha ao iniciar o download.", null)
        }
    }

    private fun installDownloadedApk(manager: DownloadManager, downloadId: Long) {
        if (!activityVisible) return
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
            val settingsIntent = Intent(
                Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                Uri.parse("package:" + packageName)
            ).addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            startActivity(settingsIntent)
            Toast.makeText(
                this,
                "Permita instalações para Miau Treino e toque novamente na notificação do download.",
                Toast.LENGTH_LONG
            ).show()
            return
        }
        val apkUri = manager.getUriForDownloadedFile(downloadId) ?: return
        val installIntent = Intent(Intent.ACTION_VIEW).apply {
            setDataAndType(apkUri, "application/vnd.android.package-archive")
            addFlags(Intent.FLAG_ACTIVITY_NEW_TASK or Intent.FLAG_GRANT_READ_URI_PERMISSION)
        }
        startActivity(installIntent)
    }

    private fun registerDownloadReceiver() {
        if (receiverRegistered) return
        val filter = IntentFilter(DownloadManager.ACTION_DOWNLOAD_COMPLETE)
        if (Build.VERSION.SDK_INT >= 33) {
            registerReceiver(downloadCompleteReceiver, filter, Context.RECEIVER_NOT_EXPORTED)
        } else {
            @Suppress("DEPRECATION")
            registerReceiver(downloadCompleteReceiver, filter)
        }
        receiverRegistered = true
    }

    private fun isTrustedReleaseUrl(value: String): Boolean {
        val uri = Uri.parse(value)
        return uri.scheme == "https" &&
            uri.host == "github.com" &&
            uri.path?.startsWith("/claralimasilva/miau-treino/releases/download/") == true
    }

    private fun compareVersions(left: String, right: String): Int {
        val first = left.split(".").map { it.toIntOrNull() ?: 0 }
        val second = right.split(".").map { it.toIntOrNull() ?: 0 }
        val count = maxOf(first.size, second.size)
        for (index in 0 until count) {
            val a = first.getOrElse(index) { 0 }
            val b = second.getOrElse(index) { 0 }
            if (a != b) return a.compareTo(b)
        }
        return 0
    }

    override fun onResume() {
        super.onResume()
        activityVisible = true
    }

    override fun onPause() {
        activityVisible = false
        super.onPause()
    }

    override fun onDestroy() {
        if (receiverRegistered) {
            unregisterReceiver(downloadCompleteReceiver)
            receiverRegistered = false
        }
        backupPicker.close()
        executor.shutdownNow()
        super.onDestroy()
    }

    companion object {
        private const val REQUEST_NOTIFICATIONS = 8401
        private const val LATEST_RELEASE_URL =
            "https://api.github.com/repos/claralimasilva/miau-treino/releases/latest"
        private const val APK_ASSET_NAME = "miau-treino.apk"
    }
}
