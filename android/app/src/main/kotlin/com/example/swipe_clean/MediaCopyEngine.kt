package com.example.swipe_clean

import android.app.Activity
import android.content.ClipData
import android.content.ContentUris
import android.content.Intent
import android.media.MediaExtractor
import android.media.MediaFormat
import android.provider.MediaStore
import androidx.core.content.FileProvider
import androidx.annotation.OptIn
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.common.util.UnstableApi
import androidx.media3.effect.Presentation
import androidx.media3.transformer.Composition
import androidx.media3.transformer.EditedMediaItem
import androidx.media3.transformer.Effects
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.Transformer
import io.flutter.plugin.common.MethodChannel
import java.io.ByteArrayOutputStream
import java.io.File
import java.util.UUID
import java.util.concurrent.Executors

/** 원본을 수정하지 않고 앱 전용 임시 사본만 만든다. 동시에 하나의 영상만 처리한다. */
@OptIn(markerClass = [UnstableApi::class])
class MediaCopyEngine(private val activity: Activity) {
    private val worker = Executors.newSingleThreadExecutor()
    private val directory = File(activity.cacheDir, "swipe-copies")
    private val shareDirectory = File(activity.cacheDir, "swipe-share")
    private class Job(val result: MethodChannel.Result, val output: File) {
        @Volatile var cancelled = false
        var transformer: Transformer? = null
    }
    private var active: Job? = null

    fun clearStale() {
        worker.execute {
            directory.listFiles()?.forEach { it.delete() }
            val cutoff = System.currentTimeMillis() - 24L * 60 * 60 * 1000
            shareDirectory.listFiles()?.filter { it.lastModified() < cutoff }?.forEach { it.delete() }
        }
    }

    // Android에는 공통 Live Photo/연사 식별자가 없으므로 이름 추정 대신 실제 RAW MIME만 사용한다.
    fun specialMedia(ids: List<String>, result: MethodChannel.Result) {
        worker.execute {
            val rows = try {
                val numeric = ids.mapNotNull { it.toLongOrNull() }.distinct()
                val found = mutableListOf<Map<String, Any>>()
                if (numeric.isNotEmpty()) {
                    val idColumn = MediaStore.MediaColumns._ID
                    val mimeColumn = MediaStore.MediaColumns.MIME_TYPE
                    val selection = idColumn + " IN (" + numeric.joinToString(",") { "?" } + ")"
                    activity.contentResolver.query(MediaStore.Images.Media.EXTERNAL_CONTENT_URI,
                        arrayOf(idColumn, mimeColumn), selection, numeric.map { it.toString() }.toTypedArray(), null)?.use { cursor ->
                        while (cursor.moveToNext()) {
                            val mime = cursor.getString(1)?.lowercase().orEmpty()
                            if (mime in setOf("image/x-adobe-dng","image/dng","image/x-canon-cr2","image/x-canon-cr3",
                                "image/x-nikon-nef","image/x-sony-arw","image/x-fuji-raf","image/x-panasonic-rw2","image/x-raw")) {
                                found.add(mapOf("id" to cursor.getLong(0).toString(),"kinds" to listOf("raw")))
                            }
                        }
                    }
                }
                found
            } catch (_: Exception) { null }
            activity.runOnUiThread { result.success(rows) }
        }
    }

    fun jpegSource(id: String?, result: MethodChannel.Result) {
        val mediaId = id?.toLongOrNull()
        if (mediaId == null) { result.success(null); return }
        worker.execute {
            val data = try {
                val uri = ContentUris.withAppendedId(MediaStore.Images.Media.EXTERNAL_CONTENT_URI, mediaId)
                val limit = 16 * 1024 * 1024
                val eligible = activity.contentResolver.query(uri,
                    arrayOf(MediaStore.MediaColumns.SIZE, MediaStore.MediaColumns.MIME_TYPE,
                        MediaStore.MediaColumns.WIDTH, MediaStore.MediaColumns.HEIGHT), null, null, null)?.use {
                    it.moveToFirst() && it.getLong(0) in 1..limit.toLong() &&
                        it.getString(1).equals("image/jpeg", ignoreCase = true) &&
                        it.getLong(2) * it.getLong(3) in 1..24000000L
                } == true
                if (!eligible) throw IllegalArgumentException()
                activity.contentResolver.openInputStream(uri)?.use { input ->
                    val buffer = ByteArray(65536)
                    val output = ByteArrayOutputStream()
                    while (true) {
                        val n = input.read(buffer)
                        if (n < 0) break
                        if (output.size() + n > limit) throw IllegalArgumentException()
                        output.write(buffer, 0, n)
                    }
                    output.toByteArray()
                }
            } catch (_: Exception) { null }
            activity.runOnUiThread { result.success(data) }
        }
    }

    fun video(id: String?, target: Int, result: MethodChannel.Result) {
        val mediaId = id?.toLongOrNull()
        if (active != null || mediaId == null || target !in listOf(720, 1080)) { result.success(null); return }
        if (!directory.exists() && !directory.mkdirs()) { result.success(null); return }
        val job = Job(result, File(directory, UUID.randomUUID().toString() + ".mp4"))
        active = job
        worker.execute {
            try {
                val uri = ContentUris.withAppendedId(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, mediaId)
                val bytes = activity.contentResolver.query(uri, arrayOf(MediaStore.MediaColumns.SIZE, MediaStore.MediaColumns.MIME_TYPE), null, null, null)?.use {
                    if (!it.moveToFirst() || it.getString(1) !in listOf("video/mp4", "video/quicktime")) 0L else it.getLong(0)
                } ?: 0L
                if (bytes !in 1..500_000_000L || directory.usableSpace < bytes + 64_000_000L) throw IllegalArgumentException()
                val extractor = MediaExtractor()
                val inputFormat = try {
                    extractor.setDataSource(activity, uri, null)
                    val formats = (0 until extractor.trackCount).map { extractor.getTrackFormat(it) }
                    val videos = formats.filter { it.getString(MediaFormat.KEY_MIME)?.startsWith("video/") == true }
                    val audio = formats.filter { it.getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true }
                    if (videos.size != 1 || audio.size > 1 || videos.size + audio.size != formats.size) throw IllegalArgumentException()
                    val format = videos.single()
                    val mime = format.getString(MediaFormat.KEY_MIME)
                    if (mime !in listOf("video/avc", "video/hevc")) throw IllegalArgumentException()
                    if (format.containsKey(MediaFormat.KEY_COLOR_TRANSFER) && format.getInteger(MediaFormat.KEY_COLOR_TRANSFER) in listOf(6,7)) throw IllegalArgumentException()
                    val duration = format.getLong(MediaFormat.KEY_DURATION)
                    val width = format.getInteger(MediaFormat.KEY_WIDTH)
                    val height = format.getInteger(MediaFormat.KEY_HEIGHT)
                    if (duration !in 1..900_000_000L || width !in 1..4096 || height !in 1..4096) throw IllegalArgumentException()
                    val rotate = if (format.containsKey(MediaFormat.KEY_ROTATION)) format.getInteger(MediaFormat.KEY_ROTATION) else 0
                    Triple(minOf(target, if (rotate == 90 || rotate == 270) width else height), duration, audio.isNotEmpty())
                } finally { extractor.release() }
                activity.runOnUiThread {
                    if (active !== job || job.cancelled) { job.output.delete(); return@runOnUiThread }
                    try {
                        val listener = object : Transformer.Listener {
                            override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                                // 결과 파일의 길이 및 오디오 트랙 보존을 별도로 확인한다.
                                val valid = try {
                                    val check = MediaExtractor()
                                    try {
                                        check.setDataSource(job.output.path)
                                        val formats = (0 until check.trackCount).map { check.getTrackFormat(it) }
                                        val video = formats.single { it.getString(MediaFormat.KEY_MIME)?.startsWith("video/") == true }
                                        val audio = formats.any { it.getString(MediaFormat.KEY_MIME)?.startsWith("audio/") == true }
                                        kotlin.math.abs(video.getLong(MediaFormat.KEY_DURATION) - inputFormat.second) <= 1_000_000L &&
                                            audio == inputFormat.third
                                    } finally { check.release() }
                                } catch (_: Exception) { false }
                                finish(job, if (valid && job.output.length() in 1 until bytes) mapOf(
                                    "path" to job.output.path, "originalBytes" to bytes, "outputBytes" to job.output.length()) else null)
                            }
                            override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) { finish(job, null) }
                        }
                        val transformer = Transformer.Builder(activity)
                            .setVideoMimeType(MimeTypes.VIDEO_H264).setAudioMimeType(MimeTypes.AUDIO_AAC)
                            .addListener(listener).build()
                        job.transformer = transformer
                        val edited = EditedMediaItem.Builder(MediaItem.fromUri(uri))
                            .setEffects(Effects(emptyList(), listOf(Presentation.createForHeight(inputFormat.first))))
                            .build()
                        transformer.start(edited, job.output.path)
                    } catch (_: Exception) { finish(job, null) }
                }
            } catch (_: Exception) { activity.runOnUiThread { finish(job, null) } }
        }
    }

    private fun finish(job: Job, value: Map<String, Any>?) {
        if (active !== job) { job.output.delete(); return }
        active = null
        if (value == null) job.output.delete()
        job.result.success(value)
    }

    fun cancel() {
        val job = active ?: return
        job.cancelled = true
        active = null
        try { job.transformer?.cancel() } catch (_: Exception) {}
        job.output.delete()
        job.result.success(null)
    }

    fun release(path: String?) {
        if (path == null) return
        try {
            val file = File(path).canonicalFile
            if (file.parentFile == directory.canonicalFile && file.extension == "mp4") file.delete()
        } catch (_: Exception) {}
    }

    fun shareJpeg(bytes: ByteArray?, result: MethodChannel.Result) {
        if (bytes == null || bytes.size !in 4..16 * 1024 * 1024 ||
            bytes[0] != 0xff.toByte() || bytes[1] != 0xd8.toByte()) { result.success(false); return }
        try {
            shareDirectory.mkdirs()
            val file = File(shareDirectory, "SwipeClean-" + UUID.randomUUID() + ".jpg")
            file.writeBytes(bytes)
            val uri = FileProvider.getUriForFile(activity, activity.packageName + ".copies", file)
            val intent = Intent(Intent.ACTION_SEND).setType("image/jpeg")
                .putExtra(Intent.EXTRA_STREAM, uri).addFlags(Intent.FLAG_GRANT_READ_URI_PERMISSION)
            intent.clipData = ClipData.newUri(activity.contentResolver, "SwipeClean copy", uri)
            activity.startActivity(Intent.createChooser(intent, null))
            result.success(true)
        } catch (_: Exception) { result.success(false) }
    }

    fun destroy() { cancel(); worker.shutdownNow() }
}
