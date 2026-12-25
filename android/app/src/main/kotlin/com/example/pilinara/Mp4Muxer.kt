package com.example.pilinara

import android.media.MediaCodec
import android.media.MediaExtractor
import android.media.MediaFormat
import android.media.MediaMuxer
import java.io.File
import java.nio.ByteBuffer
import kotlin.math.max

/**
 * 把缓存里的 DASH 视频流和音频流按原编码封装进一个 MP4 容器。
 * 只做 remux，不重新编码，画质和音质不会变化。
 */
object Mp4Muxer {
    private const val DEFAULT_BUFFER_SIZE = 1024 * 1024

    private class TrackReader(
        private val extractor: MediaExtractor,
        private var buffer: ByteBuffer,
    ) {
        val info = MediaCodec.BufferInfo()

        fun next(): Boolean {
            val sampleSize = extractor.sampleSize
            if (sampleSize < 0L) return false
            if (sampleSize > Int.MAX_VALUE.toLong()) {
                throw IllegalStateException("缓存样本过大")
            }
            val size = sampleSize.toInt()
            if (size > buffer.capacity()) {
                buffer = ByteBuffer.allocateDirect(size)
            }
            buffer.clear()
            val read = extractor.readSampleData(buffer, 0)
            if (read < 0) return false
            val isSync = (extractor.sampleFlags and MediaExtractor.SAMPLE_FLAG_SYNC) != 0
            val pts = extractor.sampleTime
            extractor.advance()
            info.set(
                0,
                read,
                max(0L, pts),
                if (isSync) MediaCodec.BUFFER_FLAG_KEY_FRAME else 0,
            )
            return true
        }

        fun writeTo(muxer: MediaMuxer, trackIndex: Int): Long {
            buffer.position(0)
            muxer.writeSampleData(trackIndex, buffer, info)
            return info.size.toLong()
        }
    }

    fun mux(
        videoPath: String,
        audioPath: String?,
        outputPath: String,
        onProgress: (Float) -> Unit,
    ) {
        val videoFile = File(videoPath)
        if (!videoFile.isFile) throw IllegalStateException("缺少视频缓存文件")
        val audioFile = audioPath?.let { File(it) }
        if (audioFile != null && !audioFile.isFile) {
            throw IllegalStateException("缺少音频缓存文件")
        }
        if (videoFile.length() <= 0L || (audioFile != null && audioFile.length() <= 0L)) {
            throw IllegalStateException("缓存文件不完整")
        }

        val outputFile = File(outputPath)
        outputFile.parentFile?.mkdirs()
        val tempFile = File(outputFile.parentFile, "${outputFile.name}.tmp")
        if (tempFile.exists()) tempFile.delete()

        val videoExtractor = MediaExtractor()
        val audioExtractor = audioFile?.let { MediaExtractor() }
        var muxer: MediaMuxer? = null
        var muxerStarted = false

        try {
            videoExtractor.setDataSource(videoPath)
            val videoTrack = findTrack(videoExtractor, "video/")
            if (videoTrack < 0) throw IllegalStateException("视频缓存中没有视频轨道")
            videoExtractor.selectTrack(videoTrack)
            val videoFormat = videoExtractor.getTrackFormat(videoTrack)

            var audioTrack = -1
            var audioFormat: MediaFormat? = null
            if (audioExtractor != null && audioPath != null) {
                audioExtractor.setDataSource(audioPath)
                audioTrack = findTrack(audioExtractor, "audio/")
                if (audioTrack < 0) throw IllegalStateException("音频缓存中没有音频轨道")
                audioExtractor.selectTrack(audioTrack)
                audioFormat = audioExtractor.getTrackFormat(audioTrack)
            }

            val m = MediaMuxer(tempFile.absolutePath, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
            muxer = m
            if (videoFormat.containsKey(MediaFormat.KEY_ROTATION)) {
                val rotation = videoFormat.getInteger(MediaFormat.KEY_ROTATION)
                if (rotation != 0) m.setOrientationHint(rotation)
            }
            val muxVideoTrack = try {
                m.addTrack(videoFormat)
            } catch (e: IllegalArgumentException) {
                throw IllegalStateException("当前设备不支持合成该视频编码", e)
            }
            val muxAudioTrack = if (audioFormat != null) {
                try {
                    m.addTrack(audioFormat)
                } catch (e: IllegalArgumentException) {
                    throw IllegalStateException("当前设备不支持合成该音频编码", e)
                }
            } else {
                -1
            }
            m.start()
            muxerStarted = true

            val videoBuffer = ByteBuffer.allocateDirect(max(DEFAULT_BUFFER_SIZE, videoFormat.bufferSize()))
            val audioBuffer = if (audioFormat != null) {
                ByteBuffer.allocateDirect(max(DEFAULT_BUFFER_SIZE, audioFormat.bufferSize()))
            } else {
                ByteBuffer.allocateDirect(DEFAULT_BUFFER_SIZE)
            }
            val videoReader = TrackReader(videoExtractor, videoBuffer)
            val audioReader = if (audioExtractor != null && audioFormat != null) {
                TrackReader(audioExtractor, audioBuffer)
            } else {
                null
            }

            var videoHas = videoReader.next()
            var audioHas = audioReader?.next() ?: false
            val totalBytes = videoFile.length() + (audioFile?.length() ?: 0L)
            var processedBytes = 0L
            var lastPercent = -1

            fun reportProgress() {
                if (totalBytes <= 0L) return
                val fraction = (processedBytes.toDouble() / totalBytes.toDouble())
                    .coerceIn(0.0, 1.0)
                    .toFloat()
                val percent = (fraction * 100).toInt()
                if (percent != lastPercent) {
                    lastPercent = percent
                    onProgress(fraction)
                }
            }

            reportProgress()
            while (videoHas || audioHas) {
                val takeVideo = videoHas && (
                    !audioHas ||
                        videoReader.info.presentationTimeUs <= audioReader!!.info.presentationTimeUs
                    )
                if (takeVideo) {
                    processedBytes += videoReader.writeTo(m, muxVideoTrack)
                    videoHas = videoReader.next()
                } else {
                    processedBytes += audioReader!!.writeTo(m, muxAudioTrack)
                    audioHas = audioReader.next()
                }
                reportProgress()
            }

            m.stop()
            muxerStarted = false
            m.release()
            muxer = null

            onProgress(1f)
            if (outputFile.exists()) outputFile.delete()
            if (!tempFile.renameTo(outputFile)) {
                tempFile.copyTo(outputFile, overwrite = true)
                tempFile.delete()
            }
        } finally {
            videoExtractor.release()
            audioExtractor?.release()
            muxer?.let { m ->
                if (muxerStarted) runCatching { m.stop() }
                runCatching { m.release() }
            }
            if (tempFile.exists()) tempFile.delete()
        }
    }

    private fun findTrack(extractor: MediaExtractor, mimePrefix: String): Int {
        for (i in 0 until extractor.trackCount) {
            val mime = extractor.getTrackFormat(i).getString(MediaFormat.KEY_MIME)
            if (mime != null && mime.startsWith(mimePrefix)) return i
        }
        return -1
    }

    private fun MediaFormat.bufferSize(): Int {
        if (!containsKey(MediaFormat.KEY_MAX_INPUT_SIZE)) return DEFAULT_BUFFER_SIZE
        return max(DEFAULT_BUFFER_SIZE, getInteger(MediaFormat.KEY_MAX_INPUT_SIZE))
    }
}