package app.cenaria.video

import android.content.ContentValues
import android.graphics.Bitmap
import android.media.MediaMetadataRetriever
import android.os.Build
import android.provider.MediaStore
import java.io.File
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.SignalInfo
import org.godotengine.godot.plugin.UsedByGodot

/**
 * Singleton "CenariaVideo" para o Godot: recebe quadros RGBA e grava um MP4 H.264.
 * Mesma interface do plugin iOS: begin / add_frame / finish, com "" como sucesso
 * e a mensagem de erro caso contrário.
 */
class CenariaVideoPlugin(godot: Godot) : GodotPlugin(godot) {

    private var encoder: Mp4Encoder? = null

    override fun getPluginName() = "CenariaVideo"

    private val framesProgress = SignalInfo("frames_progress", Integer::class.java, Integer::class.java)
    private val framesDone = SignalInfo("frames_done", String::class.java)

    override fun getPluginSignals() = setOf(framesProgress, framesDone)

    /**
     * Quadros de um vídeo em JPEG (dir/00000.jpg, …), fps por segundo, com o lado maior até maxEdge.
     * Assíncrono: emite frames_progress(feitos, total) e, no fim, frames_done(erro).
     */
    @UsedByGodot
    fun extract_frames(path: String, dir: String, fps: Int, maxEdge: Int) {
        Thread {
            val error = try {
                extract(path, File(dir), fps, maxEdge)
                ""
            } catch (e: Exception) {
                e.message ?: e.javaClass.simpleName
            }
            emitSignal(framesDone.name, error)
        }.start()
    }

    private fun extract(path: String, dir: File, fps: Int, maxEdge: Int) {
        dir.mkdirs()
        val video = MediaMetadataRetriever()
        try {
            video.setDataSource(path)
            fun meta(key: Int) = video.extractMetadata(key)?.toLongOrNull() ?: 0L
            val millis = meta(MediaMetadataRetriever.METADATA_KEY_DURATION)
            var width = meta(MediaMetadataRetriever.METADATA_KEY_VIDEO_WIDTH).toInt()
            var height = meta(MediaMetadataRetriever.METADATA_KEY_VIDEO_HEIGHT).toInt()
            require(millis > 0 && width > 0 && height > 0) { "o aparelho não consegue ler este vídeo" }
            // vídeo gravado de lado: o quadro já vem girado
            if (meta(MediaMetadataRetriever.METADATA_KEY_VIDEO_ROTATION) % 180 != 0L) width = height.also { height = width }
            val scale = minOf(1.0, maxEdge.toDouble() / maxOf(width, height))
            val w = (width * scale).toInt() / 2 * 2
            val h = (height * scale).toInt() / 2 * 2
            val total = maxOf((millis * fps / 1000).toInt(), 1)
            for (i in 0 until total) {
                val us = i * 1_000_000L / fps
                val frame: Bitmap = (if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.O_MR1)
                    video.getScaledFrameAtTime(us, MediaMetadataRetriever.OPTION_CLOSEST, w, h)
                else
                    video.getFrameAtTime(us, MediaMetadataRetriever.OPTION_CLOSEST)?.let { Bitmap.createScaledBitmap(it, w, h, true) })
                    ?: throw IllegalStateException("não consegui ler o quadro $i")
                File(dir, "%05d.jpg".format(java.util.Locale.US, i)).outputStream().use {
                    frame.compress(Bitmap.CompressFormat.JPEG, 85, it)
                }
                frame.recycle()
                if (i % 6 == 0) emitSignal(framesProgress.name, i + 1, total)
            }
        } finally {
            video.release()
        }
    }

    @UsedByGodot
    fun begin(path: String, width: Int, height: Int, fps: Int, bitrate: Int): String {
        if (encoder != null) return "já existe uma gravação em andamento"
        return try {
            encoder = Mp4Encoder(path, width, height, fps, bitrate).also { it.start() }
            ""
        } catch (e: Exception) {
            encoder = null
            e.message ?: e.javaClass.simpleName
        }
    }

    @UsedByGodot
    fun add_frame(rgba: ByteArray, index: Int): String {
        val enc = encoder ?: return "gravação não iniciada"
        return try {
            enc.encodeFrame(rgba, index)
            ""
        } catch (e: Exception) {
            e.message ?: e.javaClass.simpleName
        }
    }

    @UsedByGodot
    fun finish(): String {
        val enc = encoder ?: return "gravação não iniciada"
        encoder = null
        return try {
            enc.finish()
            ""
        } catch (e: Exception) {
            e.message ?: e.javaClass.simpleName
        }
    }

    /** Copia o MP4 para a galeria (Filmes/Cenaria). Sem permissão extra no Android 10+. */
    @UsedByGodot
    fun save_to_gallery(path: String): String {
        val ctx = activity ?: return "sem activity"
        val src = File(path)
        if (!src.exists()) return "arquivo não encontrado"
        if (Build.VERSION.SDK_INT < Build.VERSION_CODES.Q) return "galeria exige Android 10 ou mais novo"
        return try {
            val values = ContentValues().apply {
                put(MediaStore.Video.Media.DISPLAY_NAME, src.name)
                put(MediaStore.Video.Media.MIME_TYPE, "video/mp4")
                put(MediaStore.Video.Media.RELATIVE_PATH, "Movies/Cenaria")
            }
            val uri = ctx.contentResolver.insert(MediaStore.Video.Media.EXTERNAL_CONTENT_URI, values)
                ?: return "não consegui criar o arquivo na galeria"
            ctx.contentResolver.openOutputStream(uri)?.use { out -> src.inputStream().use { it.copyTo(out) } }
            ""
        } catch (e: Exception) {
            e.message ?: e.javaClass.simpleName
        }
    }
}
