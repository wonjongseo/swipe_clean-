package com.example.swipe_clean

import android.provider.MediaStore
import android.content.ContentUris
import android.util.Size
import android.view.WindowManager
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.media.MediaMetadataRetriever
import android.os.CancellationSignal
import android.os.Build
import android.os.StatFs
import android.os.Environment
import java.io.File
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors
import java.util.concurrent.ConcurrentHashMap
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val analysisExecutor = Executors.newSingleThreadExecutor()
    private val signals = ConcurrentHashMap<Long, CancellationSignal>()
    @Volatile private var cancelledThrough = 0L
    private fun cancelled(token: Long?): Boolean = token != null && token <= cancelledThrough

    // 백그라운드 진입 시 화면 유지 플래그를 해제한다.
    override fun onStop() {
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        super.onStop()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // 이전 비정상 종료에서 남은 분석 임시 파일만 정리한다.
        analysisExecutor.execute {
            File(cacheDir, "swipe-analysis").listFiles()?.forEach { it.delete() }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "swipe_clean/device").setMethodCallHandler { call, result ->
            if (call.method == "setAnalysisAwake") {
                if (call.argument<Boolean>("enabled") == true) {
                    window.addFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                } else {
                    window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
                }
                result.success(null)
                return@setMethodCallHandler
            }
            if (call.method == "cancelAnalysis") {
                val token = call.argument<Number>("token")?.toLong()
                if (token != null) {
                    cancelledThrough = maxOf(cancelledThrough, token)
                    signals[token]?.cancel()
                }
                result.success(null)
            } else if (call.method == "releaseOriginal") {
                val root = File(cacheDir, "swipe-analysis").canonicalPath + File.separator
                val file = File(call.argument<String>("path") ?: "")
                if (file.canonicalPath.startsWith(root)) file.delete()
                result.success(null)
            } else if (call.method in listOf("analysisInfo", "localThumbnail", "localOriginal")) {
                val token = call.argument<Number>("analysisToken")?.toLong()
                analysisExecutor.execute {
                    try {
                        if (cancelled(token)) throw InterruptedException()
                        val id = call.argument<String>("id")!!.toLong()
                        val uri = ContentUris.withAppendedId(MediaStore.Files.getContentUri("external"), id)
                        val value: Any? = when (call.method) {
                            "analysisInfo" -> {
                                val pathColumn = if (Build.VERSION.SDK_INT >= 29) MediaStore.MediaColumns.RELATIVE_PATH else MediaStore.MediaColumns.DATA
                                contentResolver.query(uri, arrayOf(MediaStore.MediaColumns.SIZE, MediaStore.MediaColumns.DISPLAY_NAME, pathColumn, MediaStore.MediaColumns.MIME_TYPE), null, null, null)?.use { cursor ->
                                    if (!cursor.moveToFirst()) null else {
                                        val name = cursor.getString(1).orEmpty().lowercase()
                                        val path = cursor.getString(2).orEmpty().lowercase()
                                        val mime = cursor.getString(3).orEmpty()
                                        val labels = listOf("screenshot", "screen_shot", "screen shot", "スクリーンショット", "스크린샷", "화면 캡처", "화면캡처")
                                        val screenshot = mime.startsWith("image/") && labels.any { name.contains(it) || path.contains(it) }
                                        mapOf("bytes" to if (cursor.isNull(0)) null else cursor.getLong(0), "screenshot" to screenshot)
                                    }
                                }
                            }
                            "localOriginal" -> {
                                val dir = File(cacheDir, "swipe-analysis"); dir.mkdirs()
                                val file = File.createTempFile("original-", ".bin", dir)
                                try {
                                    contentResolver.openInputStream(uri)?.use { input ->
                                        file.outputStream().use { output ->
                                            val buffer = ByteArray(64 * 1024)
                                            while (true) {
                                                if (cancelled(token)) throw InterruptedException()
                                                val count = input.read(buffer)
                                                if (count < 0) break
                                                output.write(buffer, 0, count)
                                            }
                                        }
                                    } ?: throw Exception("unavailable")
                                    if (cancelled(token)) throw InterruptedException()
                                    file.absolutePath
                                } catch (error: Exception) { file.delete(); throw error }
                            }
                            else -> {
                                val targetSize = (call.argument<Int>("size") ?: 256).coerceIn(128, 1080)
                                val signal = CancellationSignal()
                                if (token != null) signals[token] = signal
                                val bitmap = try {
                                    if (cancelled(token)) throw InterruptedException()
                                    if (Build.VERSION.SDK_INT >= 29) {
                                        contentResolver.loadThumbnail(uri, Size(targetSize, targetSize), signal)
                                    } else {
                                        val mime = contentResolver.getType(uri).orEmpty()
                                        if (mime.startsWith("video/")) {
                                            val retriever = MediaMetadataRetriever()
                                            try {
                                                retriever.setDataSource(this, uri)
                                                retriever.getFrameAtTime(-1, MediaMetadataRetriever.OPTION_CLOSEST_SYNC)?.let { original ->
                                                    val scale = minOf(1f, targetSize.toFloat() / maxOf(original.width, original.height))
                                                    val scaled = Bitmap.createScaledBitmap(original, maxOf(1,(original.width * scale).toInt()), maxOf(1,(original.height * scale).toInt()), true)
                                                    if (scaled !== original) original.recycle()
                                                    scaled
                                                }
                                            } finally { retriever.release() }
                                        } else {
                                            val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                                            contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, options) }
                                            options.inSampleSize = maxOf(1, maxOf(options.outWidth, options.outHeight) / targetSize)
                                            options.inJustDecodeBounds = false
                                            contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, options) }
                                        }
                                    }
                                } finally {
                                    if (token != null) signals.remove(token)
                                }
                                bitmap?.let {
                                    try {
                                        if (cancelled(token)) null else ByteArrayOutputStream().use { output ->
                                            it.compress(Bitmap.CompressFormat.JPEG, 85, output); output.toByteArray()
                                        }
                                    } finally { it.recycle() }
                                }
                            }
                        }
                        runOnUiThread { result.success(value) }
                    } catch (_: Exception) { runOnUiThread { result.success(null) } }
                }
            } else if (call.method == "storage") {
                val stat = StatFs(Environment.getDataDirectory().absolutePath)
                result.success(mapOf("total" to stat.totalBytes, "free" to stat.availableBytes, "sdk" to Build.VERSION.SDK_INT))
            } else if (call.method == "size") {
                val id = call.argument<String>("id")?.toLongOrNull()
                if (id == null) { result.success(null) } else {
                    try {
                        val uri = ContentUris.withAppendedId(MediaStore.Files.getContentUri("external"), id)
                        val cursor = contentResolver.query(uri, arrayOf(MediaStore.MediaColumns.SIZE), null, null, null)
                        val size = cursor?.use { if (it.moveToFirst() && !it.isNull(0)) it.getLong(0) else null }
                        result.success(size)
                    } catch (_: Exception) { result.success(null) }
                }
            } else { result.notImplemented() }
        }
    }

    override fun onDestroy() {
        cancelledThrough = Long.MAX_VALUE
        signals.values.forEach { it.cancel() }
        analysisExecutor.shutdown()
        super.onDestroy()
    }
}
