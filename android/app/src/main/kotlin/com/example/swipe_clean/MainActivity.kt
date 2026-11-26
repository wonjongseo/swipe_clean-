package com.example.swipe_clean

import android.provider.MediaStore
import android.content.ContentUris
import android.util.Size
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import java.io.File
import java.io.ByteArrayOutputStream
import java.util.concurrent.Executors
import java.security.KeyFactory
import java.security.Signature
import java.security.spec.X509EncodedKeySpec
import android.util.Base64
import android.os.Build
import android.os.StatFs
import android.os.Environment
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    private val analysisExecutor = Executors.newSingleThreadExecutor()
    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "swipe_clean/device").setMethodCallHandler { call, result ->
            if (call.method == "verifyPurchase") {
                try {
                    val key = KeyFactory.getInstance("RSA").generatePublic(X509EncodedKeySpec(Base64.decode(call.argument<String>("key"), Base64.DEFAULT)))
                    val verifier = Signature.getInstance("SHA1withRSA")
                    verifier.initVerify(key)
                    verifier.update(call.argument<String>("data")!!.toByteArray(Charsets.UTF_8))
                    result.success(verifier.verify(Base64.decode(call.argument<String>("signature"), Base64.DEFAULT)))
                } catch (_: Exception) { result.success(false) }
            } else if (call.method == "releaseOriginal") {
                val root = File(cacheDir, "swipe-analysis").canonicalPath + File.separator
                val file = File(call.argument<String>("path") ?: "")
                if (file.canonicalPath.startsWith(root)) file.delete()
                result.success(null)
            } else if (call.method in listOf("analysisInfo", "localThumbnail", "localOriginal")) {
                analysisExecutor.execute {
                    try {
                        val id = call.argument<String>("id")!!.toLong()
                        val uri = ContentUris.withAppendedId(MediaStore.Files.getContentUri("external"), id)
                        val value: Any? = when (call.method) {
                            "analysisInfo" -> contentResolver.query(uri, arrayOf(MediaStore.MediaColumns.SIZE, MediaStore.MediaColumns.DISPLAY_NAME), null, null, null)?.use { cursor ->
                                if (cursor.moveToFirst()) mapOf("bytes" to cursor.getLong(0), "screenshot" to cursor.getString(1).lowercase().contains("screenshot")) else null
                            }
                            "localOriginal" -> {
                                val dir = File(cacheDir, "swipe-analysis"); dir.mkdirs()
                                val file = File.createTempFile("original-", ".bin", dir)
                                try {
                                    contentResolver.openInputStream(uri)?.use { input -> file.outputStream().use { output -> input.copyTo(output) } } ?: throw Exception("unavailable")
                                    file.absolutePath
                                } catch (error: Exception) { file.delete(); throw error }
                            }
                            else -> {
                                val targetSize = (call.argument<Int>("size") ?: 256).coerceIn(128, 1080)
                                val bitmap = if (Build.VERSION.SDK_INT >= 29) contentResolver.loadThumbnail(uri, Size(targetSize,targetSize), null) else {
                                    val options = BitmapFactory.Options().apply { inJustDecodeBounds = true }
                                    contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, options) }
                                    options.inSampleSize = maxOf(1, maxOf(options.outWidth, options.outHeight) / targetSize)
                                    options.inJustDecodeBounds = false
                                    contentResolver.openInputStream(uri)?.use { BitmapFactory.decodeStream(it, null, options) }
                                }
                                bitmap?.let { val output = ByteArrayOutputStream(); it.compress(Bitmap.CompressFormat.JPEG, 85, output); it.recycle(); output.toByteArray() }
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
}
