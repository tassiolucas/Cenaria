package app.cenaria.video

import android.media.Image

/** Converte RGBA8 para a imagem YUV 4:2:0 do codec, respeitando row/pixel stride de cada plano. */
object RgbaToYuv {
    fun convert(rgba: ByteArray, width: Int, height: Int, image: Image) {
        val planes = image.planes
        val yPlane = planes[0]
        val uPlane = planes[1]
        val vPlane = planes[2]
        val yBuf = yPlane.buffer
        val uBuf = uPlane.buffer
        val vBuf = vPlane.buffer
        val yRow = yPlane.rowStride
        val yPix = yPlane.pixelStride
        val uRow = uPlane.rowStride
        val uPix = uPlane.pixelStride
        val vRow = vPlane.rowStride
        val vPix = vPlane.pixelStride

        for (y in 0 until height) {
            var src = y * width * 4
            var dst = y * yRow
            for (x in 0 until width) {
                val r = rgba[src].toInt() and 0xff
                val g = rgba[src + 1].toInt() and 0xff
                val b = rgba[src + 2].toInt() and 0xff
                // BT.601 limited range
                yBuf.put(dst, (((66 * r + 129 * g + 25 * b + 128) shr 8) + 16).toByte())
                src += 4
                dst += yPix
            }
        }
        for (y in 0 until height / 2) {
            for (x in 0 until width / 2) {
                // média de 2x2 pixels
                var r = 0; var g = 0; var b = 0
                for (dy in 0..1) for (dx in 0..1) {
                    val s = ((y * 2 + dy) * width + (x * 2 + dx)) * 4
                    r += rgba[s].toInt() and 0xff
                    g += rgba[s + 1].toInt() and 0xff
                    b += rgba[s + 2].toInt() and 0xff
                }
                r = r shr 2; g = g shr 2; b = b shr 2
                val u = ((-38 * r - 74 * g + 112 * b + 128) shr 8) + 128
                val v = ((112 * r - 94 * g - 18 * b + 128) shr 8) + 128
                uBuf.put(y * uRow + x * uPix, u.toByte())
                vBuf.put(y * vRow + x * vPix, v.toByte())
            }
        }
    }
}
