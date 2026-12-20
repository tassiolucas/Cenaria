package app.cenaria.video

import android.media.MediaCodec
import android.media.MediaCodecInfo
import android.media.MediaFormat
import android.media.MediaMuxer
import java.io.File

/**
 * Codificador H.264 síncrono: cada quadro RGBA vira YUV 4:2:0 na imagem de entrada do codec,
 * com o tempo de apresentação calculado pelo índice do quadro (index / fps), então nenhum
 * quadro é perdido ou duplicado, mesmo que o render demore.
 */
class Mp4Encoder(
    private val path: String,
    private val width: Int,
    private val height: Int,
    private val fps: Int,
    private val bitrate: Int,
) {
    private lateinit var codec: MediaCodec
    private lateinit var muxer: MediaMuxer
    private var track = -1
    private var muxerStarted = false
    private val info = MediaCodec.BufferInfo()

    fun start() {
        require(width % 2 == 0 && height % 2 == 0) { "largura e altura precisam ser pares" }
        File(path).parentFile?.mkdirs()
        val format = MediaFormat.createVideoFormat(MediaFormat.MIMETYPE_VIDEO_AVC, width, height).apply {
            setInteger(MediaFormat.KEY_COLOR_FORMAT, MediaCodecInfo.CodecCapabilities.COLOR_FormatYUV420Flexible)
            setInteger(MediaFormat.KEY_BIT_RATE, bitrate)
            setInteger(MediaFormat.KEY_FRAME_RATE, fps)
            setInteger(MediaFormat.KEY_I_FRAME_INTERVAL, 1)
        }
        codec = MediaCodec.createEncoderByType(MediaFormat.MIMETYPE_VIDEO_AVC)
        codec.configure(format, null, null, MediaCodec.CONFIGURE_FLAG_ENCODE)
        codec.start()
        muxer = MediaMuxer(path, MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4)
    }

    fun encodeFrame(rgba: ByteArray, index: Int) {
        require(rgba.size >= width * height * 4) { "quadro com ${rgba.size} bytes, esperado ${width * height * 4}" }
        val inIndex = dequeueInput()
        val image = codec.getInputImage(inIndex) ?: error("codec sem imagem de entrada")
        RgbaToYuv.convert(rgba, width, height, image)
        val ptsUs = index * 1_000_000L / fps
        codec.queueInputBuffer(inIndex, 0, width * height * 3 / 2, ptsUs, 0)
        drain(false)
    }

    fun finish() {
        val inIndex = dequeueInput()
        codec.queueInputBuffer(inIndex, 0, 0, 0, MediaCodec.BUFFER_FLAG_END_OF_STREAM)
        drain(true)
        codec.stop()
        codec.release()
        if (muxerStarted) muxer.stop()
        muxer.release()
        if (!muxerStarted) error("nenhum quadro foi codificado")
    }

    private fun dequeueInput(): Int {
        repeat(200) {
            val i = codec.dequeueInputBuffer(10_000)
            if (i >= 0) return i
            drain(false)
        }
        error("codec não liberou buffer de entrada")
    }

    private fun drain(endOfStream: Boolean) {
        while (true) {
            val out = codec.dequeueOutputBuffer(info, if (endOfStream) 10_000 else 0)
            when {
                out == MediaCodec.INFO_TRY_AGAIN_LATER -> if (!endOfStream) return
                out == MediaCodec.INFO_OUTPUT_FORMAT_CHANGED -> {
                    check(!muxerStarted) { "formato mudou duas vezes" }
                    track = muxer.addTrack(codec.outputFormat)
                    muxer.start()
                    muxerStarted = true
                }
                out >= 0 -> {
                    val buf = codec.getOutputBuffer(out) ?: error("buffer de saída nulo")
                    if (info.flags and MediaCodec.BUFFER_FLAG_CODEC_CONFIG != 0) info.size = 0
                    if (info.size > 0 && muxerStarted) {
                        buf.position(info.offset)
                        buf.limit(info.offset + info.size)
                        muxer.writeSampleData(track, buf, info)
                    }
                    codec.releaseOutputBuffer(out, false)
                    if (info.flags and MediaCodec.BUFFER_FLAG_END_OF_STREAM != 0) return
                }
            }
        }
    }
}
