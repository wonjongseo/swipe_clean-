package com.example.swipe_clean

import android.Manifest
import android.content.Intent
import android.net.Uri
import android.content.pm.PackageManager
import android.provider.MediaStore
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.latin.TextRecognizerOptions
import com.google.mlkit.vision.text.korean.KoreanTextRecognizerOptions
import com.google.mlkit.vision.text.japanese.JapaneseTextRecognizerOptions
import com.google.mlkit.vision.text.chinese.ChineseTextRecognizerOptions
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
    private val mediaCopies by lazy { MediaCopyEngine(this) }
    private var systemChannel: MethodChannel? = null
    private var foreground = false
    private var pendingRoute: String? = null
    private var sharedIds: List<String> = emptyList()
    private var reminderPermission: Pair<MethodChannel.Result, Triple<Int, Int, Int>>? = null

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        setIntent(intent)
        SystemFeatures.routeFrom(intent)?.let {
            pendingRoute = it
            sharedIds = SystemFeatures.verifiedSharedIds(this, intent)
            systemChannel?.invokeMethod("routeAvailable", null)
        }
    }

    override fun onRequestPermissionsResult(requestCode: Int, permissions: Array<out String>, grantResults: IntArray) {
        super.onRequestPermissionsResult(requestCode, permissions, grantResults)
        if (requestCode != 4101) return
        val request = reminderPermission ?: return
        reminderPermission = null
        request.first.success(grantResults.firstOrNull() == PackageManager.PERMISSION_GRANTED &&
            SystemFeatures.scheduleReminder(this, true, request.second.first, request.second.second, request.second.third))
    }

    private fun setupSystem(engine: FlutterEngine) {
        pendingRoute = SystemFeatures.routeFrom(intent)
        sharedIds = SystemFeatures.verifiedSharedIds(this, intent)
        systemChannel = MethodChannel(engine.dartExecutor.binaryMessenger, "swipe_clean/system").also { channel ->
            channel.setMethodCallHandler { call, result ->
                when (call.method) {
                    "takeRoute" -> {
                        result.success(pendingRoute)
                        pendingRoute = null
                        // 재생성 시 같은 인텐트를 반복 처리하지 않는다.
                        setIntent(Intent(Intent.ACTION_MAIN))
                    }
                    "takeSharedIds" -> {
                        result.success(sharedIds)
                        sharedIds = emptyList()
                    }
                    "snapshot" -> {
                        SystemFeatures.snapshot(this, call.argument<Boolean>("available") == true,
                            call.argument<Int>("today") ?: 0, call.argument<Int>("goal") ?: 20,
                            call.argument<String>("day"), call.argument<Number>("updatedAt")?.toLong() ?: 0L)
                        result.success(null)
                    }
                    "reminder" -> {
                        val enabled = call.argument<Boolean>("enabled") == true
                        val hour = call.argument<Int>("hour") ?: 19
                        val minute = call.argument<Int>("minute") ?: 0
                        val days = call.argument<Int>("weekdays") ?: 127
                        if (days !in 1..127 || reminderPermission != null) {
                            result.success(false)
                        } else if (enabled && Build.VERSION.SDK_INT >= 33 &&
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                            reminderPermission = result to Triple(hour, minute, days)
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 4101)
                        } else {
                            result.success(SystemFeatures.scheduleReminder(this, enabled, hour, minute, days))
                        }
                    }
                    "analysisStatus" -> {
                        SystemFeatures.analysisProgress(this, call.argument<Boolean>("running") == true && foreground,
                            call.argument<Int>("processed") ?: 0, call.argument<Int>("total") ?: 0)
                        result.success(null)
                    }
                    "recognizeText" -> {
                        val bytes = call.argument<ByteArray>("bytes")
                        if (bytes == null || bytes.size > 4 * 1024 * 1024) {
                            result.success(null)
                        } else {
                            analysisExecutor.execute {
                                try {
                                    val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                                    BitmapFactory.decodeByteArray(bytes, 0, bytes.size, options)
                                    if (options.outWidth !in 1..2000 || options.outHeight !in 1..2000) throw IllegalArgumentException()
                                    val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size) ?: throw IllegalArgumentException()
                                    val recognizer = when (call.argument<String>("language")) {
                                        "ko" -> TextRecognition.getClient(KoreanTextRecognizerOptions.Builder().build())
                                        "ja" -> TextRecognition.getClient(JapaneseTextRecognizerOptions.Builder().build())
                                        "zh" -> TextRecognition.getClient(ChineseTextRecognizerOptions.Builder().build())
                                        else -> TextRecognition.getClient(TextRecognizerOptions.DEFAULT_OPTIONS)
                                    }
                                    recognizer.process(InputImage.fromBitmap(bitmap, 0))
                                        .addOnCompleteListener { task ->
                                            val text = if (task.isSuccessful) task.result.text.take(16000) else null
                                            bitmap.recycle()
                                            recognizer.close()
                                            result.success(text)
                                        }
                                } catch (_: Exception) { runOnUiThread { result.success(null) } }
                            }
                        }
                    }
                    else -> result.notImplemented()
                }
            }
        }
    }

    private val analysisExecutor = Executors.newSingleThreadExecutor()
    private val signals = ConcurrentHashMap<Long, CancellationSignal>()
    @Volatile private var cancelledThrough = 0L
    private fun cancelled(token: Long?): Boolean = token != null && token <= cancelledThrough

    // 백그라운드 진입 시 화면 유지 플래그를 해제한다.
    override fun onStart() {
        super.onStart()
        foreground = true
    }

    override fun onStop() {
        foreground = false
        mediaCopies.cancel()
        window.clearFlags(WindowManager.LayoutParams.FLAG_KEEP_SCREEN_ON)
        SystemFeatures.analysisProgress(this, false)
        super.onStop()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        setupSystem(flutterEngine)
        mediaCopies.clearStale()
        SystemFeatures.analysisProgress(this, false)
        // 이전 비정상 종료에서 남은 분석 임시 파일만 정리한다.
        analysisExecutor.execute {
            File(cacheDir, "swipe-analysis").listFiles()?.forEach { it.delete() }
        }
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "swipe_clean/device").setMethodCallHandler { call, result ->
            when (call.method) {
                "copyJpegSource" -> { mediaCopies.jpegSource(call.argument<String>("id"), result); return@setMethodCallHandler }
                "prepareVideoCopy" -> { mediaCopies.video(call.argument<String>("id"), call.argument<Int>("height") ?: 720, result); return@setMethodCallHandler }
                "cancelVideoCopy" -> { mediaCopies.cancel(); result.success(null); return@setMethodCallHandler }
                "releaseVideoCopy" -> { mediaCopies.release(call.argument<String>("path")); result.success(null); return@setMethodCallHandler }
                "shareJpegCopy" -> { mediaCopies.shareJpeg(call.argument<ByteArray>("bytes"), result); return@setMethodCallHandler }
            }
            if (call.method == "libraryToken") {
                val token = if (Build.VERSION.SDK_INT >= 30) try {
                    val volumes = MediaStore.getExternalVolumeNames(this).sorted()
                    if (volumes.isEmpty()) null else volumes.joinToString("|") { volume ->
                        volume + ":" + MediaStore.getVersion(this, volume) + ":" + MediaStore.getGeneration(this, volume)
                    }
                } catch (_: Exception) { null } else null
                result.success(token)
                return@setMethodCallHandler
            }
            if (call.method == "specialMedia") {
                val ids = call.argument<List<String>>("ids")
                if (ids == null || ids.size > 100) { result.success(null); return@setMethodCallHandler }
                mediaCopies.specialMedia(ids, result)
                return@setMethodCallHandler
            }
            if (call.method == "requestStoreReview") {
                try {
                    startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("market://details?id=" + packageName)))
                    result.success(true)
                } catch (_: Exception) {
                    try {
                        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse("https://play.google.com/store/apps/details?id=" + packageName)))
                        result.success(true)
                    } catch (_: Exception) { result.success(false) }
                }
                return@setMethodCallHandler
            }
            if (call.method == "shareSummary") {
                val text = call.argument<String>("text")
                if (text.isNullOrBlank() || text.length > 500) result.success(false)
                else try {
                    startActivity(Intent.createChooser(Intent(Intent.ACTION_SEND).setType("text/plain").putExtra(Intent.EXTRA_TEXT, text), null))
                    result.success(true)
                } catch (_: Exception) { result.success(false) }
                return@setMethodCallHandler
            }
            if (call.method == "supportInfo") {
                try {
                    @Suppress("DEPRECATION")
                    val info = packageManager.getPackageInfo(packageName, 0)
                    @Suppress("DEPRECATION")
                    val build = if (Build.VERSION.SDK_INT >= 28) info.longVersionCode.toString()
                        else info.versionCode.toString()
                    result.success(mapOf("version" to info.versionName.orEmpty(),
                        "build" to build, "os" to "Android ${Build.VERSION.RELEASE}"))
                } catch (_: Exception) { result.success(null) }
                return@setMethodCallHandler
            }
            if (call.method == "openSupportMail") {
                val subject = call.argument<String>("subject")
                val body = call.argument<String>("body")
                if (subject == null || body == null || subject.length > 200 || body.length > 4000) {
                    result.success(false)
                } else {
                    try {
                        val uri = Uri.parse("mailto:visionwill3322@gmail.com?subject=" +
                            Uri.encode(subject) + "&body=" + Uri.encode(body))
                        startActivity(Intent(Intent.ACTION_SENDTO, uri))
                        result.success(true)
                    } catch (_: Exception) { result.success(false) }
                }
                return@setMethodCallHandler
            }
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
        mediaCopies.destroy()
        reminderPermission?.first?.success(false)
        reminderPermission = null
        systemChannel?.setMethodCallHandler(null)
        cancelledThrough = Long.MAX_VALUE
        signals.values.forEach { it.cancel() }
        analysisExecutor.shutdown()
        super.onDestroy()
    }
}
