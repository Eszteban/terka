package hu.eszteban.terka

import android.Manifest
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.os.Build
import android.os.PowerManager
import androidx.core.app.ActivityCompat
import androidx.core.content.ContextCompat
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val BATTERY_OPT_CHANNEL = "hu.eszteban.terka/battery_optimization"
        private const val LIVE_TRACKING_SERVICE_CHANNEL = "hu.eszteban.terka/live_tracking_service"
        private const val REQ_POST_NOTIFICATIONS = 40702
    }

    private var pendingNotificationPermissionResult: MethodChannel.Result? = null
    private lateinit var appUpdaterHelper: AppUpdaterHelper

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        appUpdaterHelper = AppUpdaterHelper(this)

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            BATTERY_OPT_CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "isIgnoringBatteryOptimizations" -> {
                    val ignoring = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.M) {
                        val pm = getSystemService(Context.POWER_SERVICE) as PowerManager
                        pm.isIgnoringBatteryOptimizations(packageName)
                    } else {
                        true
                    }
                    result.success(ignoring)
                }
                else -> result.notImplemented()
            }
        }

        MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            LIVE_TRACKING_SERVICE_CHANNEL
        ).setMethodCallHandler { call, result ->
            when (call.method) {
                "requestNotificationPermission" -> {
                    if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
                        val granted = ContextCompat.checkSelfPermission(
                            this,
                            Manifest.permission.POST_NOTIFICATIONS
                        ) == PackageManager.PERMISSION_GRANTED
                        if (granted) {
                            result.success(true)
                        } else {
                            pendingNotificationPermissionResult?.success(false)
                            pendingNotificationPermissionResult = result
                            ActivityCompat.requestPermissions(
                                this,
                                arrayOf(Manifest.permission.POST_NOTIFICATIONS),
                                REQ_POST_NOTIFICATIONS
                            )
                        }
                    } else {
                        result.success(true)
                    }
                }
                "startOrUpdateForegroundNotification" -> {
                    val title = call.argument<String>("title")
                        ?: LiveTrackingForegroundService.DEFAULT_TITLE
                    val text = call.argument<String>("text")
                        ?: LiveTrackingForegroundService.DEFAULT_TEXT
                    try {
                        val intent = Intent(this, LiveTrackingForegroundService::class.java).apply {
                            action = LiveTrackingForegroundService.ACTION_START_OR_UPDATE
                            putExtra(LiveTrackingForegroundService.EXTRA_TITLE, title)
                            putExtra(LiveTrackingForegroundService.EXTRA_TEXT, text)
                        }
                        ContextCompat.startForegroundService(this, intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("FOREGROUND_SERVICE_ERROR", e.message, null)
                    }
                }
                "stopForegroundNotification" -> {
                    try {
                        val intent = Intent(this, LiveTrackingForegroundService::class.java)
                        stopService(intent)
                        result.success(true)
                    } catch (e: Exception) {
                        result.error("FOREGROUND_SERVICE_ERROR", e.message, null)
                    }
                }
                else -> result.notImplemented()
            }
        }

        val updaterChannel = MethodChannel(
            flutterEngine.dartExecutor.binaryMessenger,
            AppUpdaterHelper.CHANNEL_NAME
        )
        updaterChannel.setMethodCallHandler { call, result ->
            when (call.method) {
                "downloadApk" -> {
                    val url = call.argument<String>("url")
                    val fileName = call.argument<String>("fileName") ?: "terka_update.apk"
                    if (url.isNullOrBlank()) {
                        result.error("INVALID_URL", "Missing APK download URL", null)
                    } else {
                        appUpdaterHelper.downloadApk(url, fileName, updaterChannel, result)
                    }
                }
                "cancelDownload" -> {
                    appUpdaterHelper.cancelDownload()
                    result.success(null)
                }
                "installApk" -> {
                    val filePath = call.argument<String>("filePath")
                    if (filePath.isNullOrBlank()) {
                        result.error("INVALID_PATH", "Missing APK file path", null)
                    } else {
                        appUpdaterHelper.installApk(filePath, result)
                    }
                }
                else -> result.notImplemented()
            }
        }
    }

    @Deprecated("Deprecated in Java")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (::appUpdaterHelper.isInitialized &&
            appUpdaterHelper.handleActivityResult(requestCode)
        ) {
            return
        }
        @Suppress("DEPRECATION")
        super.onActivityResult(requestCode, resultCode, data)
    }

    override fun onDestroy() {
        if (::appUpdaterHelper.isInitialized) {
            appUpdaterHelper.dispose()
        }
        super.onDestroy()
    }

    override fun onRequestPermissionsResult(
        requestCode: Int,
        permissions: Array<out String>,
        grantResults: IntArray
    ) {
        if (requestCode == REQ_POST_NOTIFICATIONS) {
            val granted = grantResults.isNotEmpty() &&
                grantResults[0] == PackageManager.PERMISSION_GRANTED
            pendingNotificationPermissionResult?.success(granted)
            pendingNotificationPermissionResult = null
            return
        }
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
    }
}
