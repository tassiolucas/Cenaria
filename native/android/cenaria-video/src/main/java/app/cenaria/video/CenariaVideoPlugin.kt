package app.cenaria.video

import android.content.ContentValues
import android.os.Build
import android.provider.MediaStore
import java.io.File
import org.godotengine.godot.Godot
import org.godotengine.godot.plugin.GodotPlugin
import org.godotengine.godot.plugin.UsedByGodot

/**
 * Singleton "CenariaVideo" para o Godot: recebe quadros RGBA e grava um MP4 H.264.
 * Mesma interface do plugin iOS: begin / add_frame / finish, com "" como sucesso
 * e a mensagem de erro caso contrário.
 */
class CenariaVideoPlugin(godot: Godot) : GodotPlugin(godot) {

    private var encoder: Mp4Encoder? = null

    override fun getPluginName() = "CenariaVideo"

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
