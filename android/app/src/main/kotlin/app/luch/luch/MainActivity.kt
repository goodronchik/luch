package app.luch.luch

import android.Manifest
import android.app.DownloadManager
import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.Bundle
import android.provider.OpenableColumns
import android.webkit.MimeTypeMap
import androidx.core.content.FileProvider
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream
import java.util.UUID

class MainActivity : FlutterActivity() {
    companion object {
        private const val CHANNEL = "app.luch.luch/deep_link"
        private const val NOTIF_CHANNEL_ID = "luch_transfers"
        private const val SHARE_CACHE_TTL_MS = 24L * 60L * 60L * 1000L
    }

    private var methodChannel: MethodChannel? = null
    private var initialLink: String? = null
    private var initialShare: Map<String, Any?>? = null
    private var notifCounter = 100

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        cleanOldShareCache()
        initialLink = extractLink(intent)
        initialShare = extractShare(intent)
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, CHANNEL)
        methodChannel = channel
        channel.setMethodCallHandler { call, result ->
            when (call.method) {
                "getInitialLink" -> {
                    val link = initialLink
                    initialLink = null
                    result.success(link)
                }
                "getInitialShare" -> {
                    val share = initialShare
                    initialShare = null
                    result.success(share)
                }
                "openFolder" -> {
                    result.success(openDownloadsFolder())
                }
                "shareFile" -> {
                    val path = call.argument<String>("path")
                    result.success(shareLocalFile(path))
                }
                "notify" -> {
                    val title = call.argument<String>("title") ?: "Луч"
                    val body = call.argument<String>("body") ?: ""
                    showNotification(title, body)
                    result.success(true)
                }
                "setForegroundTransfer" -> {
                    val active = call.argument<Boolean>("active") ?: false
                    val title = call.argument<String>("title") ?: "Передача «Луч»"
                    val body = call.argument<String>("body") ?: "Идёт обмен данными..."
                    updateForegroundTransferService(active, title, body)
                    result.success(true)
                }
                else -> result.notImplemented()
            }
        }
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        val channel = methodChannel
        val link = extractLink(intent)
        if (link != null) {
            if (channel != null) {
                channel.invokeMethod("onLink", link)
            } else {
                initialLink = link
            }
            return
        }
        val share = extractShare(intent)
        if (share != null) {
            if (channel != null) {
                channel.invokeMethod("onShare", share)
            } else {
                initialShare = share
            }
        }
    }

    private fun cleanOldShareCache() {
        try {
            val dir = File(cacheDir, "shared_incoming")
            if (!dir.exists() || !dir.isDirectory) return
            val cutoff = System.currentTimeMillis() - SHARE_CACHE_TTL_MS
            dir.listFiles()?.forEach { file ->
                if (file.isFile && file.lastModified() < cutoff) {
                    file.delete()
                }
            }
        } catch (_: Exception) {
        }
    }

    private fun updateForegroundTransferService(active: Boolean, title: String, body: String) {
        try {
            val svcIntent = Intent(this, TransferForegroundService::class.java)
            if (!active) {
                svcIntent.action = TransferForegroundService.ACTION_STOP
                startService(svcIntent)
                return
            }
            svcIntent.action = TransferForegroundService.ACTION_START
            svcIntent.putExtra(TransferForegroundService.EXTRA_TITLE, title)
            svcIntent.putExtra(TransferForegroundService.EXTRA_BODY, body)
            if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
                startForegroundService(svcIntent)
            } else {
                startService(svcIntent)
            }
        } catch (_: Exception) {
        }
    }

    private fun extractLink(intent: Intent?): String? {
        if (intent == null || intent.action != Intent.ACTION_VIEW) return null
        return intent.dataString
    }

    @Suppress("DEPRECATION")
    private fun extractShare(intent: Intent?): Map<String, Any?>? {
        if (intent == null) return null
        val action = intent.action ?: return null
        if (action != Intent.ACTION_SEND && action != Intent.ACTION_SEND_MULTIPLE) {
            return null
        }

        val paths = mutableListOf<String>()
        if (action == Intent.ACTION_SEND) {
            val uri = intent.getParcelableExtra<Uri>(Intent.EXTRA_STREAM)
            if (uri != null) {
                copySharedUri(uri)?.let { paths.add(it) }
            }
        } else {
            val list = intent.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM)
            if (list != null) {
                for (uri in list) {
                    copySharedUri(uri)?.let { paths.add(it) }
                }
            }
        }

        val sharedText = intent.getStringExtra(Intent.EXTRA_TEXT)?.trim()
        if (paths.isEmpty() && sharedText.isNullOrEmpty()) return null
        return mapOf(
            "text" to sharedText,
            "paths" to paths
        )
    }

    private fun copySharedUri(uri: Uri): String? {
        return try {
            val fileName = resolveDisplayName(uri) ?: "file_${UUID.randomUUID().toString().take(8)}"
            val safeName = fileName.replace(Regex("[\\\\/:*?\"<>|]"), "_")
            val dir = File(cacheDir, "shared_incoming").apply { mkdirs() }
            val outFile = File(dir, "${System.currentTimeMillis()}_$safeName")
            contentResolver.openInputStream(uri)?.use { input ->
                FileOutputStream(outFile).use { output ->
                    input.copyTo(output)
                }
            } ?: return null
            outFile.absolutePath
        } catch (_: Exception) {
            null
        }
    }

    private fun resolveDisplayName(uri: Uri): String? {
        if (uri.scheme == "file") return File(uri.path ?: return null).name
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { c ->
            if (c.moveToFirst()) {
                val idx = c.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                if (idx >= 0) return c.getString(idx)
            }
        }
        return uri.lastPathSegment
    }

    private fun openDownloadsFolder(): Boolean {
        val candidates = listOf(
            Intent(Intent.ACTION_VIEW).apply {
                setDataAndType(
                    Uri.parse("content://com.android.externalstorage.documents/document/primary%3ADownload%2FLuch"),
                    "vnd.android.document/directory"
                )
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            },
            Intent(DownloadManager.ACTION_VIEW_DOWNLOADS).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
        )
        for (candidate in candidates) {
            try {
                startActivity(candidate)
                return true
            } catch (_: Exception) {
            }
        }
        return false
    }

    private fun shareLocalFile(path: String?): Boolean {
        if (path.isNullOrBlank()) return false
        val file = File(path)
        if (!file.exists()) return false
        return try {
            val uri = FileProvider.getUriForFile(this, "${packageName}.fileprovider", file)
            val ext = file.extension.lowercase()
            val mime = MimeTypeMap.getSingleton().getMimeTypeFromExtension(ext) ?: "*/*"
            val shareIntent = Intent(Intent.ACTION_SEND).apply {
                type = mime
                putExtra(Intent.EXTRA_STREAM, uri)
                addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            }
            startActivity(Intent.createChooser(shareIntent, "Поделиться файлом"))
            true
        } catch (_: Exception) {
            false
        }
    }

    @Suppress("DEPRECATION")
    private fun showNotification(title: String, body: String) {
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU &&
            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED
        ) {
            return
        }
        val manager = getSystemService(Context.NOTIFICATION_SERVICE) as NotificationManager
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            val channel = NotificationChannel(
                NOTIF_CHANNEL_ID,
                "Передачи «Луч»",
                NotificationManager.IMPORTANCE_DEFAULT
            )
            manager.createNotificationChannel(channel)
        }
        val launchIntent = packageManager.getLaunchIntentForPackage(packageName)
        val pendingIntent = if (launchIntent != null) {
            PendingIntent.getActivity(
                this,
                0,
                launchIntent,
                PendingIntent.FLAG_UPDATE_CURRENT or PendingIntent.FLAG_IMMUTABLE
            )
        } else null

        val builder = if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O) {
            Notification.Builder(this, NOTIF_CHANNEL_ID)
        } else {
            Notification.Builder(this)
        }
        builder.setContentTitle(title)
            .setContentText(body)
            .setSmallIcon(applicationInfo.icon)
            .setAutoCancel(true)
        if (pendingIntent != null) {
            builder.setContentIntent(pendingIntent)
        }
        manager.notify(++notifCounter, builder.build())
    }
}
