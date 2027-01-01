package com.office360.office360

import android.content.Intent
import android.net.Uri
import android.os.Build
import android.provider.OpenableColumns
import android.provider.Settings
import android.webkit.MimeTypeMap
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.EventChannel
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.io.FileOutputStream

class MainActivity : FlutterActivity() {
    companion object {
        private const val METHOD_CHANNEL = "com.office360/open_with"
        private const val EVENT_CHANNEL = "com.office360/open_with_events"
        private const val MAX_COPY_BYTES = 200L * 1024L * 1024L // 200 MB safety cap
    }

    private var eventSink: EventChannel.EventSink? = null
    private var pendingFile: Map<String, String>? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)

        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, METHOD_CHANNEL)
            .setMethodCallHandler { call, result ->
                when (call.method) {
                    "getInitialFile" -> {
                        val file = pendingFile
                        pendingFile = null
                        result.success(file)
                    }
                    "openDefaultAppSettings" -> {
                        result.success(openDefaultAppSettings())
                    }
                    else -> result.notImplemented()
                }
            }

        EventChannel(flutterEngine.dartExecutor.binaryMessenger, EVENT_CHANNEL)
            .setStreamHandler(object : EventChannel.StreamHandler {
                override fun onListen(arguments: Any?, events: EventChannel.EventSink?) {
                    eventSink = events
                    val file = pendingFile
                    if (file != null) {
                        pendingFile = null
                        events?.success(file)
                    }
                }

                override fun onCancel(arguments: Any?) {
                    eventSink = null
                }
            })

        handleIntent(intent, isInitial = true)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        handleIntent(intent, isInitial = false)
    }

    private fun handleIntent(intent: Intent?, isInitial: Boolean) {
        if (intent == null) return
        val uri: Uri? = when (intent.action) {
            Intent.ACTION_VIEW -> intent.data
            Intent.ACTION_SEND -> extractStreamUri(intent)
            else -> null
        }
        if (uri == null) return

        val mimeHint = intent.type ?: try {
            contentResolver.getType(uri)
        } catch (_: Exception) {
            null
        }

        // Copy content:// or file:// streams on a background thread so large
        // documents never block the UI thread or trigger an ANR.
        Thread {
            val payload = copyUriToCache(uri, mimeHint) ?: return@Thread
            runOnUiThread {
                val sink = eventSink
                if (!isInitial && sink != null) {
                    sink.success(payload)
                } else if (isInitial) {
                    pendingFile = payload
                    // If Dart already subscribed before the copy finished, emit immediately.
                    if (sink != null) {
                        pendingFile = null
                        sink.success(payload)
                    }
                } else {
                    pendingFile = payload
                }
            }
        }.start()
    }

    @Suppress("DEPRECATION")
    private fun extractStreamUri(intent: Intent): Uri? {
        return if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.TIRAMISU) {
            intent.getParcelableExtra(Intent.EXTRA_STREAM, Uri::class.java)
        } else {
            intent.getParcelableExtra(Intent.EXTRA_STREAM)
        }
    }

    private fun copyUriToCache(uri: Uri, mimeType: String?): Map<String, String>? {
        return try {
            val resolvedName = sanitizeFileName(resolveDisplayName(uri, mimeType))
            val cacheFolder = File(cacheDir, "open_with").apply { mkdirs() }
            val dest = File(cacheFolder, "${System.currentTimeMillis()}_$resolvedName")

            val opened = contentResolver.openInputStream(uri) ?: return null
            opened.use { input ->
                FileOutputStream(dest).use { output ->
                    val buffer = ByteArray(16 * 1024)
                    var total = 0L
                    while (true) {
                        val read = input.read(buffer)
                        if (read <= 0) break
                        total += read
                        if (total > MAX_COPY_BYTES) {
                            dest.delete()
                            return null
                        }
                        output.write(buffer, 0, read)
                    }
                    output.flush()
                }
            }

            mapOf(
                "path" to dest.absolutePath,
                "name" to resolvedName,
                "mimeType" to (mimeType ?: "")
            )
        } catch (_: Exception) {
            null
        }
    }

    private fun resolveDisplayName(uri: Uri, mimeType: String?): String {
        if (uri.scheme == "content") {
            try {
                contentResolver.query(
                    uri,
                    arrayOf(OpenableColumns.DISPLAY_NAME),
                    null,
                    null,
                    null
                )?.use { cursor ->
                    if (cursor.moveToFirst()) {
                        val idx = cursor.getColumnIndex(OpenableColumns.DISPLAY_NAME)
                        if (idx >= 0) {
                            val name = cursor.getString(idx)
                            if (!name.isNullOrBlank()) return name
                        }
                    }
                }
            } catch (_: Exception) {
                // Fall back to URI last path segment below.
            }
        }

        val lastSeg = uri.lastPathSegment
        if (!lastSeg.isNullOrBlank()) {
            val base = lastSeg.substringAfterLast('/').substringAfterLast(':')
            if (base.isNotBlank()) return ensureExtension(base, mimeType)
        }

        return ensureExtension("document_${System.currentTimeMillis()}", mimeType)
    }

    private fun ensureExtension(name: String, mimeType: String?): String {
        if (name.contains('.') && name.substringAfterLast('.').length in 1..6) {
            return name
        }
        val ext = if (!mimeType.isNullOrBlank()) {
            MimeTypeMap.getSingleton().getExtensionFromMimeType(mimeType)
        } else {
            null
        }
        return if (!ext.isNullOrBlank()) "$name.$ext" else name
    }

    private fun sanitizeFileName(raw: String): String {
        val cleaned = raw
            .replace('\\', '_')
            .replace('/', '_')
            .replace("..", "_")
            .trim()
        return if (cleaned.isEmpty()) "document" else cleaned
    }

    private fun openDefaultAppSettings(): Boolean {
        val pkgUri = Uri.parse("package:$packageName")
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.S) {
            try {
                val intent = Intent(Settings.ACTION_APP_OPEN_BY_DEFAULT_SETTINGS, pkgUri).apply {
                    addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
                }
                if (intent.resolveActivity(packageManager) != null) {
                    startActivity(intent)
                    return true
                }
            } catch (_: Exception) {
                // Fall back to standard App Info screen below.
            }
        }
        return try {
            val fallback = Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, pkgUri).apply {
                addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
            }
            startActivity(fallback)
            true
        } catch (_: Exception) {
            false
        }
    }
}
