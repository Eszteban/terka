package hu.eszteban.terka

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Build
import android.os.Handler
import android.os.Looper
import android.provider.Settings
import androidx.core.content.FileProvider
import io.flutter.plugin.common.MethodChannel
import java.io.BufferedInputStream
import java.io.File
import java.io.FileOutputStream
import java.net.HttpURLConnection
import java.net.URL
import java.util.concurrent.Executors
import java.util.concurrent.atomic.AtomicBoolean

class AppUpdaterHelper(private val activity: Activity) {
    companion object {
        const val CHANNEL_NAME = "hu.eszteban.terka/app_updater"
        private const val REQ_UNKNOWN_APP_SOURCES = 40703
        private const val MAX_REDIRECTS = 5
        private const val BUFFER_SIZE = 16 * 1024
        private const val PROGRESS_INTERVAL_MS = 80L
    }

    private val executor = Executors.newSingleThreadExecutor()
    private val mainHandler = Handler(Looper.getMainLooper())
    private val cancelRequested = AtomicBoolean(false)

    @Volatile
    private var activeConnection: HttpURLConnection? = null
    private var pendingInstallPath: String? = null
    private var pendingInstallResult: MethodChannel.Result? = null

    fun downloadApk(
        url: String,
        fileName: String,
        channel: MethodChannel,
        result: MethodChannel.Result
    ) {
        cancelRequested.set(false)
        val safeName = sanitizeApkFileName(fileName)

        executor.execute {
            val updatesDir = File(activity.cacheDir, "updates")
            if (!updatesDir.exists()) {
                updatesDir.mkdirs()
            }
            cleanupOldUpdates(updatesDir)

            val partFile = File(updatesDir, "$safeName.part")
            val finalFile = File(updatesDir, safeName)
            var connection: HttpURLConnection? = null

            try {
                connection = openConnectionWithRedirects(url)
                activeConnection = connection

                val statusCode = connection.responseCode
                if (statusCode !in 200..299) {
                    mainHandler.post {
                        result.error(
                            "DOWNLOAD_HTTP_ERROR",
                            "HTTP $statusCode",
                            null
                        )
                    }
                    return@execute
                }

                val totalBytes = connection.contentLengthLong
                var receivedBytes = 0L
                var lastProgressAt = 0L

                BufferedInputStream(connection.inputStream).use { input ->
                    FileOutputStream(partFile).use { output ->
                        val buffer = ByteArray(BUFFER_SIZE)
                        while (true) {
                            if (cancelRequested.get()) {
                                throw DownloadCancelledException()
                            }
                            val read = input.read(buffer)
                            if (read == -1) break
                            output.write(buffer, 0, read)
                            receivedBytes += read

                            val now = System.currentTimeMillis()
                            if (now - lastProgressAt >= PROGRESS_INTERVAL_MS) {
                                lastProgressAt = now
                                emitProgress(channel, receivedBytes, totalBytes)
                            }
                        }
                        output.flush()
                    }
                }

                emitProgress(channel, receivedBytes, totalBytes)

                if (finalFile.exists()) {
                    finalFile.delete()
                }
                if (!partFile.renameTo(finalFile)) {
                    partFile.copyTo(finalFile, overwrite = true)
                    partFile.delete()
                }

                val absolutePath = finalFile.absolutePath
                mainHandler.post { result.success(absolutePath) }
            } catch (_: DownloadCancelledException) {
                partFile.delete()
                mainHandler.post {
                    result.error("DOWNLOAD_CANCELLED", "Download cancelled", null)
                }
            } catch (e: Exception) {
                partFile.delete()
                val cancelled = cancelRequested.get()
                mainHandler.post {
                    if (cancelled) {
                        result.error("DOWNLOAD_CANCELLED", "Download cancelled", null)
                    } else {
                        result.error(
                            "DOWNLOAD_FAILED",
                            e.message ?: "Download failed",
                            null
                        )
                    }
                }
            } finally {
                activeConnection = null
                try {
                    connection?.disconnect()
                } catch (_: Exception) {
                }
            }
        }
    }

    fun cancelDownload() {
        cancelRequested.set(true)
        val conn = activeConnection
        if (conn != null) {
            executor.execute {
                try {
                    conn.disconnect()
                } catch (_: Exception) {
                }
            }
        }
    }

    fun installApk(filePath: String, result: MethodChannel.Result) {
        val file = File(filePath)
        if (!file.exists() || !file.isFile) {
            result.error("FILE_NOT_FOUND", "APK file not found", null)
            return
        }

        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
            !activity.packageManager.canRequestPackageInstalls()
        ) {
            pendingInstallResult?.success("permission_denied")
            pendingInstallPath = filePath
            pendingInstallResult = result
            try {
                val settingsIntent = Intent(
                    Settings.ACTION_MANAGE_UNKNOWN_APP_SOURCES,
                    Uri.parse("package:${activity.packageName}")
                )
                @Suppress("DEPRECATION")
                activity.startActivityForResult(settingsIntent, REQ_UNKNOWN_APP_SOURCES)
            } catch (e: Exception) {
                pendingInstallPath = null
                pendingInstallResult = null
                result.error("PERMISSION_SETTINGS_ERROR", e.message, null)
            }
            return
        }

        launchInstaller(file, result)
    }

    fun handleActivityResult(requestCode: Int): Boolean {
        if (requestCode != REQ_UNKNOWN_APP_SOURCES) {
            return false
        }

        val path = pendingInstallPath
        val result = pendingInstallResult
        pendingInstallPath = null
        pendingInstallResult = null

        if (result == null) {
            return true
        }

        val canInstall = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            activity.packageManager.canRequestPackageInstalls()
        } else {
            true
        }

        if (!canInstall || path == null) {
            result.success("permission_denied")
            return true
        }

        val file = File(path)
        if (!file.exists() || !file.isFile) {
            result.error("FILE_NOT_FOUND", "APK file not found", null)
            return true
        }

        launchInstaller(file, result)
        return true
    }

    fun dispose() {
        cancelRequested.set(true)
        try {
            activeConnection?.disconnect()
        } catch (_: Exception) {
        }
        activeConnection = null
        pendingInstallPath = null
        pendingInstallResult = null
        executor.shutdownNow()
    }

    private fun launchInstaller(file: File, result: MethodChannel.Result) {
        try {
            val uri = FileProvider.getUriForFile(
                activity,
                "${activity.packageName}.fileprovider",
                file
            )
            val intent = Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(uri, "application/vnd.android.package-archive")
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            activity.startActivity(intent)
            result.success("launched")
        } catch (e: Exception) {
            result.error("INSTALL_FAILED", e.message ?: "Failed to launch installer", null)
        }
    }

    private fun openConnectionWithRedirects(initialUrl: String): HttpURLConnection {
        var currentUrl = initialUrl
        var redirects = 0

        while (true) {
            val conn = (URL(currentUrl).openConnection() as HttpURLConnection).apply {
                instanceFollowRedirects = false
                connectTimeout = 15_000
                readTimeout = 30_000
                setRequestProperty("Accept", "application/octet-stream")
                setRequestProperty("User-Agent", "terka-app-updater")
            }

            conn.connect()
            val code = conn.responseCode
            if (code in listOf(
                    HttpURLConnection.HTTP_MOVED_PERM,
                    HttpURLConnection.HTTP_MOVED_TEMP,
                    HttpURLConnection.HTTP_SEE_OTHER,
                    307,
                    308
                )
            ) {
                val location = conn.getHeaderField("Location")
                conn.disconnect()
                if (location.isNullOrBlank() || redirects >= MAX_REDIRECTS) {
                    throw IllegalStateException("Too many redirects or missing Location header")
                }
                currentUrl = URL(URL(currentUrl), location).toString()
                redirects++
                continue
            }

            return conn
        }
    }

    private fun emitProgress(
        channel: MethodChannel,
        receivedBytes: Long,
        totalBytes: Long
    ) {
        mainHandler.post {
            channel.invokeMethod(
                "onDownloadProgress",
                mapOf(
                    "receivedBytes" to receivedBytes,
                    "totalBytes" to totalBytes
                )
            )
        }
    }

    private fun sanitizeApkFileName(raw: String): String {
        val baseName = File(raw).name.replace(Regex("[^A-Za-z0-9._-]"), "_")
        val trimmed = baseName.ifBlank { "terka_update.apk" }
        return if (trimmed.lowercase().endsWith(".apk")) trimmed else "$trimmed.apk"
    }

    private fun cleanupOldUpdates(updatesDir: File) {
        updatesDir.listFiles()?.forEach { file ->
            if (file.isFile && (file.name.endsWith(".apk") || file.name.endsWith(".part"))) {
                file.delete()
            }
        }
    }

    private class DownloadCancelledException : RuntimeException()
}
