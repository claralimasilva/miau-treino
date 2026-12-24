package com.clara.miautreino

import android.Manifest
import android.app.DownloadManager
import android.app.NotificationManager
import android.content.ActivityNotFoundException
import android.content.BroadcastReceiver
import android.content.Context
import android.content.Intent
import android.content.IntentFilter
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.os.Environment
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import android.view.WindowManager
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors

class MainActivity : FlutterActivity() {
    private val backupPicker = BackupDocumentPicker(this)
    private var fitnessBridge: FitnessBridge? = null
    private var mediaBridge: MiauMediaBridge? = null
    private var screenAwakeChannel: MethodChannel? = null
    private var screenAwakeResumed = false

    private fun setWorkoutScreenAwake(active: Boolean) {
        if (active && screenAwakeResumed) {
            window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        } else {
            window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        }
    }

    override fun onPause() {
        screenAwakeResumed = false
        setWorkoutScreenAwake(false)
        super.onPause()
    }

    @Deprecated("Used by the Android document picker")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        super.onActivityResult(requestCode, resultCode, data)
        backupPicker.onActivityResult(requestCode, resultCode, data)
        fitnessBridge?.onActivityResult(requestCode)
        if (requestCode == REQUEST_INSTALL_PERMISSION) {
            val pending = pendingInstall ?: return
            pendingInstall = null
            if (packageManager.canRequestPackageInstalls()) {
                installDownloadedApk(pending.first, pending.second)
            } else {
                pending.second.error("install_permission", null, null)
            }
        }
    }

    private var workoutChannel: MethodChannel? = null
    private val workoutStatus = WorkoutStatusNotice(this)
    private var workoutReceiverRegistered = false
    private val workoutActionReceiver = object : BroadcastReceiver() {
        override fun onReceive(context: Context, intent: Intent) {
            workoutStatus.consume(intent, fromBroadcast = true)?.let {
                workoutChannel?.invokeMethod("workoutAction", it)
            }
        }
    }
    private val notificationChannel = "com.clara.miautreino/workout_notifications"

    private val channelName = "com.clara.miautreino/app_settings"
    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private var permissionResult: MethodChannel.Result? = null
    private var pendingInstall: Pair<Long, MethodChannel.Result>? = null
    @Volatile private var verifiedDownloadId: Long = -1L

    private var gymiauInviteChannel: MethodChannel? = null
    private var gymiauNoticeChannel: MethodChannel? = null
    private var pendingGymiauInvite: String? = null
    private var pendingGymiauNotice: Map<String, String>? = null

    private fun acceptGymiauNotice(incoming: Intent?) {
        val route = GymiauNoticeDelivery.consumeTap(this, incoming) ?: return
        pendingGymiauNotice = route
        gymiauNoticeChannel?.invokeMethod("gymiauNoticeAvailable", null)
    }
    private var oauthChannel: MethodChannel? = null
    private var pendingOAuthCallback: String? = null

    private fun acceptOAuthCallback(intent: Intent?) {
        val uri = intent?.data ?: return
        if (intent.action != Intent.ACTION_VIEW || uri.scheme != "https" ||
            uri.host != "miau-conta.vercel.app" || uri.path != "/callback/miau-treino" ||
            uri.userInfo != null || uri.port != -1 || uri.fragment != null ||
            uri.getQueryParameters("state").size != 1) return
        val codes = uri.getQueryParameters("code")
        val errors = uri.getQueryParameters("error")
        if (!((codes.size == 1 && errors.isEmpty()) || (errors.size == 1 && codes.isEmpty()))) return
        pendingOAuthCallback = uri.toString()
        oauthChannel?.invokeMethod("available", null)
    }

    private fun acceptGymiauInvite(intent: Intent?) {
        val uri = intent?.data ?: return
        if (intent.action != Intent.ACTION_VIEW || uri.scheme != "miau-treino" ||
            uri.host != "gymiau" || !uri.path.isNullOrEmpty() ||
            uri.userInfo != null || uri.port != -1 || uri.fragment != null) return
        val codes = uri.getQueryParameters("gymiau")
        val code = codes.singleOrNull() ?: return
        if (!Regex("^[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}$").matches(code)) return
        pendingGymiauInvite = code.lowercase(java.util.Locale.ROOT)
        gymiauInviteChannel?.invokeMethod("gymiauInviteAvailable", null)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        acceptGymiauInvite(intent)
        acceptGymiauNotice(intent)
        acceptOAuthCallback(intent)
        workoutStatus.consume(intent)?.let { workoutChannel?.invokeMethod("workoutAction", it) }
        setIntent(intent)
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        setWorkoutScreenAwake(false)
        screenAwakeChannel?.setMethodCallHandler(null)
        screenAwakeChannel = null
        mediaBridge?.dispose()
        mediaBridge = null
        fitnessBridge?.unbind()
        gymiauInviteChannel?.setMethodCallHandler(null)
        gymiauInviteChannel = null
        gymiauNoticeChannel?.setMethodCallHandler(null)
        gymiauNoticeChannel = null
        oauthChannel?.setMethodCallHandler(null)
        oauthChannel = null
        workoutChannel?.setMethodCallHandler(null)
        workoutChannel = null
        if (workoutReceiverRegistered) {
            unregisterReceiver(workoutActionReceiver)
            workoutReceiverRegistered = false
        }
        workoutStatus.cancel()
        super.cleanUpFlutterEngine(flutterEngine)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        screenAwakeChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.clara.miautreino/workout_screen_awake",
        ).apply {
            setMethodCallHandler { call, result ->
                if (call.method != "setActive") {
                    result.notImplemented()
                } else if (call.arguments !is Boolean) {
                    result.error("invalid_active", null, null)
                } else {
                    setWorkoutScreenAwake(call.arguments as Boolean)
                    result.success(null)
                }
            }
        }
        workoutStatus.cancel()
        GymiauNoticeDelivery.refreshChannelName(this)
        acceptGymiauInvite(intent)
        acceptGymiauNotice(intent)
        acceptOAuthCallback(intent)
        oauthChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "com.clara.miautreino/oauth").apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "take" -> {
                        val callback = pendingOAuthCallback
                        pendingOAuthCallback = null
                        if (callback != null && intent?.data?.toString() == callback) {
                            setIntent(Intent(this@MainActivity, MainActivity::class.java).setAction(Intent.ACTION_MAIN))
                        }
                        result.success(callback)
                    }
                    "open" -> {
                        val url = call.argument<String>("url")
                        val uri = url?.let { Uri.parse(it) }
                        if (uri == null || uri.scheme != "https" ||
                            uri.host != "gpdlrimrskohvgcanuod.supabase.co" ||
                            uri.path != "/auth/v1/oauth/authorize" || uri.port != -1 ||
                            uri.userInfo != null || uri.fragment != null ||
                            uri.getQueryParameter("client_id") != "093ea7f5-4a7c-493a-9030-93d99788a374") {
                            result.error("invalid_oauth", null, null)
                        } else {
                            try {
                                startActivity(Intent(Intent.ACTION_VIEW, uri))
                                result.success(null)
                            } catch (_: ActivityNotFoundException) {
                                result.error("browser_unavailable", null, null)
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
        gymiauInviteChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.clara.miautreino/gymiau_invites",
        ).apply {
            setMethodCallHandler { call, result ->
                if (call.method == "takeGymiauInvite") {
                    val code = pendingGymiauInvite
                    pendingGymiauInvite = null
                    result.success(code)
                } else {
                    result.notImplemented()
                }
            }
        }
        gymiauNoticeChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            "com.clara.miautreino/gymiau_notifications",
        ).apply {
            setMethodCallHandler { call, result ->
                when (call.method) {
                    "status" -> result.success(GymiauNoticeDelivery.enabledBySystem(this@MainActivity))
                    // Only the explicit GymCats enable button calls this method.
                    "requestPermission" -> requestNotificationsPermission(result)
                    "publish" -> result.success(
                        GymiauNoticeDelivery.publish(this@MainActivity, call.argument<List<*>>("items").orEmpty(), call.argument<String>("owner")),
                    )
                    "takeGymiauNotice" -> {
                        val route = pendingGymiauNotice
                        pendingGymiauNotice = null
                        result.success(route)
                    }
                    "preparePush" -> GymiauPushDevice.prepare(this@MainActivity, call.argument("user"), result)
                    "activatePush" -> result.success(
                        GymiauPushDevice.activate(this@MainActivity, call.argument("user"), call.argument("device")),
                    )
                    "clear" -> {
                        pendingGymiauNotice = null
                        GymiauPushDevice.clear(this@MainActivity)
                        GymiauNoticeDelivery.clear(this@MainActivity)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
        }
        backupPicker.bind(flutterEngine.dartExecutor.binaryMessenger)
        mediaBridge = MiauMediaBridge(this, flutterEngine.dartExecutor.binaryMessenger)
        // Optional integration cannot prevent the main activity from opening.
        try {
            val bridge = FitnessBridge(this)
            bridge.bind(flutterEngine.dartExecutor.binaryMessenger)
            fitnessBridge = bridge
        } catch (error: LinkageError) {
            android.util.Log.w("MiauStartup", "Fitness bridge unavailable: " + error.javaClass.simpleName)
        } catch (error: Exception) {
            android.util.Log.w("MiauStartup", "Fitness bridge unavailable: " + error.javaClass.simpleName)
        }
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
        workoutChannel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, notificationChannel)
        if (!workoutReceiverRegistered) {
            ContextCompat.registerReceiver(
                this,
                workoutActionReceiver,
                IntentFilter().apply {
                    addAction(WorkoutStatusNotice.SERIES_ACTION)
                    addAction(WorkoutStatusNotice.SKIP_ACTION)
                    addDataScheme("miau-treino")
                },
                ContextCompat.RECEIVER_NOT_EXPORTED,
            )
            workoutReceiverRegistered = true
        }
        workoutChannel?.setMethodCallHandler { call, result ->
            when (call.method) {
                "cancelWorkoutStatus" -> {
                    workoutStatus.cancel()
                    result.success(null)
                }
                "showWorkoutStatus" -> {
                    result.success(
                        workoutStatus.show(
                            call.argument<Number>("started")?.toLong() ?: 0L,
                            call.argument<Number>("rest")?.toLong() ?: 0L,
                            call.argument<String>("setKey").orEmpty(),
                            call.argument<String>("workoutName").orEmpty(),
                            call.argument<String>("exerciseName").orEmpty(),
                            call.argument<Boolean>("canSkipRest") ?: false,
                        ) { deadline ->
                            workoutChannel?.invokeMethod("workoutAction", "elapsed:$deadline")
                        },
                    )
                }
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
                    "canRequestWorkoutNotifications" -> result.success(canRequestWorkoutNotifications())
                    "appNotificationsAllowed" -> result.success(
                        getSystemService(NotificationManager::class.java)?.areNotificationsEnabled() == true,
                    )
                    "openWorkoutNotificationSettings" -> {
                        try {
                            workoutStatus.openSettings()
                            result.success(null)
                        } catch (_: ActivityNotFoundException) {
                            result.error("settings_unavailable", "Configurações indisponíveis.", null)
                        }
                    }
                    "openAppNotificationSettings" -> {
                        try {
                            startActivity(
                                Intent(Settings.ACTION_APP_NOTIFICATION_SETTINGS)
                                    .putExtra(Settings.EXTRA_APP_PACKAGE, packageName),
                            )
                            result.success(null)
                        } catch (_: ActivityNotFoundException) {
                            result.error("settings_unavailable", "Configurações indisponíveis.", null)
                        }
                    }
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
                    "workoutAttendance", "correctWorkoutAttendance" -> {
                        try {
                            if (call.method == "workoutAttendance") {
                                result.success(WorkoutReminder.attendance(this))
                            } else {
                                WorkoutReminder.correctAttendance(this, requireNotNull(call.argument<String>("day")))
                                result.success(null)
                            }
                        } catch (error: Exception) {
                            result.error("attendance_failed", error.message, null)
                        }
                    }
                    "workoutReminderTime" -> result.success(WorkoutReminder.time(this))
                    "workoutReminderDays" -> result.success(WorkoutReminder.days(this).sorted())
                    "configureWorkoutReminder" -> {
                        val minute = call.argument<Int>("minuteOfDay")
                        val days = call.argument<List<Int>>("days")?.toSet() ?: WorkoutReminder.days(this)
                        if (minute != null && (minute !in 0..1439 || days.isEmpty() || days.any { it !in 1..7 })) {
                            result.error("invalid_time", null, null)
                        } else {
                            try {
                                WorkoutReminder.configure(this, minute, days)
                                result.success(null)
                            } catch (error: Exception) {
                                result.error("reminder_failed", error.message, null)
                            }
                        }
                    }
                    "checkForUpdate" -> checkForUpdate(result)
                    "openReleasePage" -> {
                        try {
                            startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://github.com/claralimasilva/miau-treino/releases/latest")))
                            result.success(null)
                        } catch (error: Exception) {
                            result.error("browser_unavailable", null, null)
                        }
                    }
                    "startUpdateDownload" -> {
                        val downloadUrl = call.argument<String>("url")
                        if (downloadUrl == null || !isTrustedReleaseUrl(downloadUrl)) {
                            result.error("invalid_url", "URL de release inválida.", null)
                        } else {
                            enqueueUpdateDownload(downloadUrl, result)
                        }
                    }
                    "updateDownloadStatus" -> verifyDownloadStatus(
                        (call.argument<Number>("id") ?: -1).toLong(), result
                    )
                    "installUpdate" -> installDownloadedApk(
                        (call.argument<Number>("id") ?: -1).toLong(), result
                    )
                    else -> result.notImplemented()
                }
            }
    }

    private fun canRequestWorkoutNotifications(): Boolean {
        if (Build.VERSION.SDK_INT < 33 ||
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) == PackageManager.PERMISSION_GRANTED
        ) return false
        val asked = getSharedPreferences("miau_permissions", Context.MODE_PRIVATE)
            .getBoolean("notification_prompted", false)
        return !asked || shouldShowRequestPermissionRationale(Manifest.permission.POST_NOTIFICATIONS)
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
        getSharedPreferences("miau_permissions", Context.MODE_PRIVATE)
            .edit().putBoolean("notification_prompted", true).apply()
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
            try {
                val prefs = getSharedPreferences("miau_updates", Context.MODE_PRIVATE)
                val release = AndroidUpdateManifestSource(prefs).latest()
                val currentVersion = packageManager.getPackageInfo(packageName, 0).versionName ?: "0.0.0"
                val response = mapOf(
                    "available" to (compareVersions(release.tag.removePrefix("v"), currentVersion) > 0),
                    "tag" to release.tag,
                    "currentVersion" to currentVersion,
                    "downloadUrl" to release.apkUrl,
                    "notes" to release.notes
                )
                mainHandler.post { result.success(response) }
            } catch (error: UpdateManifestException) {
                mainHandler.post { result.error(error.code, error.message, null) }
            } catch (_: Exception) {
                mainHandler.post { result.error("network_error", "Falha ao consultar a versão publicada.", null) }
            }
        }
    }

    private fun clearLocalAppData() {
        FitnessWork.stop(this)
        RestAlarm.clear(this)
        GymiauPushDevice.clear(this)
        GymiauNoticeDelivery.clear(this, reset = true)
        WorkoutReminder.reset(this)
        val downloads = getSharedPreferences("miau_updates", Context.MODE_PRIVATE)
        val downloadId = downloads.getLong("download_id", -1L)
        if (downloadId > 0) {
            val manager = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
            manager.remove(downloadId)
        }
        verifiedDownloadId = -1L
        downloads.edit().clear().apply()
    }

    private fun enqueueUpdateDownload(downloadUrl: String, result: MethodChannel.Result) {
        try {
            val downloads = getSharedPreferences("miau_updates", Context.MODE_PRIVATE)
            val previousId = downloads.getLong("download_id", -1L)
            val previousStatus = downloadStatus(previousId)["status"]
            if (downloads.getString("download_url", null) == downloadUrl &&
                (previousStatus == "pending" || previousStatus == "complete")
            ) {
                result.success(previousId)
                return
            }
            val request = DownloadManager.Request(Uri.parse(downloadUrl))
                .setTitle("Miau Treino")
                .setDescription("Baixando atualização")
                .setMimeType("application/vnd.android.package-archive")
                .setNotificationVisibility(DownloadManager.Request.VISIBILITY_VISIBLE)
                .setAllowedOverMetered(true)
                .setAllowedOverRoaming(false)
                .setDestinationInExternalFilesDir(
                    this,
                    Environment.DIRECTORY_DOWNLOADS,
                    newUpdateDownloadFilename(),
                )
            val manager = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
            val id = manager.enqueue(request)
            verifiedDownloadId = -1L
            downloads.edit().putLong("download_id", id).putString("download_url", downloadUrl).apply()
            if (previousId > 0 && previousId != id) {
                // The previous ID belongs to this app's update download.
                runCatching { manager.remove(previousId) }
            }
            result.success(id)
        } catch (error: Exception) {
            result.error("download_failed", error.message ?: "Falha ao iniciar o download.", null)
        }
    }

    private fun downloadStatus(id: Long): Map<String, Any> {
        val storedId = getSharedPreferences("miau_updates", Context.MODE_PRIVATE)
            .getLong("download_id", -1L)
        if (id <= 0 || id != storedId) return mapOf("status" to "failed")
        val manager = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
        return manager.query(DownloadManager.Query().setFilterById(id)).use { cursor ->
            if (!cursor.moveToFirst()) return@use mapOf("status" to "failed")
            val status = when (cursor.getInt(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_STATUS))) {
                DownloadManager.STATUS_SUCCESSFUL -> "complete"
                DownloadManager.STATUS_FAILED -> "failed"
                else -> "pending"
            }
            mapOf(
                "status" to status,
                "received" to cursor.getLong(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR)),
                "total" to cursor.getLong(cursor.getColumnIndexOrThrow(DownloadManager.COLUMN_TOTAL_SIZE_BYTES)),
            )
        }
    }

    private fun verifyDownloadStatus(id: Long, result: MethodChannel.Result) {
        executor.execute {
            try {
                val status = downloadStatus(id)
                if (status["status"] != "complete" || verifiedDownloadId == id) {
                    mainHandler.post { result.success(status) }
                    return@execute
                }
                val downloads = getSharedPreferences("miau_updates", Context.MODE_PRIVATE)
                val url = downloads.getString("download_url", null)
                if (url == null || !isTrustedReleaseUrl(url)) {
                    mainHandler.post { result.error("invalid_url", null, null) }
                    return@execute
                }
                val manager = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
                val apkUri = manager.getUriForDownloadedFile(id)
                    ?: throw IllegalStateException("missing_download")
                val connection = URL("$url.sha256").openConnection() as HttpURLConnection
                val expected = try {
                    connection.connectTimeout = 10000
                    connection.readTimeout = 10000
                    connection.setRequestProperty("User-Agent", "Miau-Treino-Android")
                    connection.inputStream.use { stream ->
                        val bytes = ByteArray(513)
                        var offset = 0
                        while (offset < bytes.size) {
                            val count = stream.read(bytes, offset, bytes.size - offset)
                            if (count < 0) break
                            offset += count
                        }
                        if (offset > 512) throw IllegalArgumentException("checksum size")
                        parseUpdateChecksum(String(bytes, 0, offset, Charsets.UTF_8))
                    }
                } finally {
                    connection.disconnect()
                }
                val actual = contentResolver.openInputStream(apkUri)?.use { sha256Stream(it) }
                    ?: throw IllegalStateException("missing_download")
                if (downloads.getLong("download_id", -1L) != id) {
                    mainHandler.post { result.error("missing_download", null, null) }
                    return@execute
                }
                if (actual != expected) {
                    manager.remove(id)
                    verifiedDownloadId = -1L
                    mainHandler.post { result.error("checksum_mismatch", null, null) }
                    return@execute
                }
                verifiedDownloadId = id
                mainHandler.post { result.success(status) }
            } catch (_: Exception) {
                // A missing checksum or network failure must never authorize installation.
                mainHandler.post { result.error("checksum_unavailable", null, null) }
            }
        }
    }

    @Suppress("DEPRECATION")
    private fun installDownloadedApk(downloadId: Long, result: MethodChannel.Result) {
        try {
            val manager = getSystemService(Context.DOWNLOAD_SERVICE) as DownloadManager
            val apkUri = if (verifiedDownloadId == downloadId && downloadStatus(downloadId)["status"] == "complete") {
                manager.getUriForDownloadedFile(downloadId)
            } else null
            if (apkUri == null) {
                result.error("missing_download", null, null)
                return
            }
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O && !packageManager.canRequestPackageInstalls()) {
                val intent = Intent(Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES, Uri.parse("package:$packageName"))
                startActivityForResult(intent, REQUEST_INSTALL_PERMISSION)
                pendingInstall = downloadId to result
                return
            }
            startActivity(Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(apkUri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            })
            result.success(null)
        } catch (error: Exception) {
            result.error("install_failed", error.message, null)
        }
    }

    private fun isTrustedReleaseUrl(value: String): Boolean {
        val uri = Uri.parse(value)
        return uri.scheme == "https" &&
            uri.host == "github.com" &&
            uri.userInfo == null && uri.port == -1 && uri.query == null && uri.fragment == null &&
            uri.path?.matches(Regex("/claralimasilva/miau-treino/releases/download/v[0-9]+[.][0-9]+[.][0-9]+/miau-treino[.]apk")) == true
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

    override fun onCreate(savedInstanceState: Bundle?) {
        WorkoutNotificationVisibility.started()
        super.onCreate(savedInstanceState)
    }

    override fun onStart() {
        WorkoutNotificationVisibility.started()
        workoutStatus.onVisibilityChanged(true)
        RestAlarm.dismissNotice(this)
        FitnessWork.setForeground(true)
        super.onStart()
    }

    override fun onStop() {
        super.onStop()
        FitnessWork.setForeground(false)
        if (WorkoutNotificationVisibility.stopped(isChangingConfigurations)) {
            workoutStatus.onVisibilityChanged(false)
        }
    }

    override fun onResume() {
        screenAwakeResumed = true
        super.onResume()
        mediaBridge?.refresh()
        try {
            WorkoutReminder.ensureScheduled(this)
        } catch (error: RuntimeException) {
            android.util.Log.w("MiauStartup", "Reminder unavailable: " + error.javaClass.simpleName)
        }
    }

    override fun onDestroy() {
        pendingInstall?.second?.error("install_failed", null, null)
        pendingInstall = null
        backupPicker.close()
        fitnessBridge?.close()
        executor.shutdownNow()
        super.onDestroy()
    }

    companion object {
        private const val REQUEST_NOTIFICATIONS = 8401
        private const val REQUEST_INSTALL_PERMISSION = 8402
    }
}
