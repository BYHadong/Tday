package com.byhadong.tday

import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Matrix
import android.media.ExifInterface
import com.google.mlkit.vision.common.InputImage
import com.google.mlkit.vision.text.Text
import com.google.mlkit.vision.text.TextRecognition
import com.google.mlkit.vision.text.korean.KoreanTextRecognizerOptions
import kotlinx.coroutines.suspendCancellableCoroutine
import java.io.ByteArrayInputStream
import java.nio.ByteBuffer
import java.nio.charset.Charset
import java.nio.charset.CodingErrorAction
import kotlin.coroutines.resume
import kotlin.coroutines.resumeWithException
import kotlin.math.max
import kotlin.math.min
import kotlin.math.roundToInt

/**
 * On-device Korean + Latin OCR (ML Kit) and MS949/UTF-8 text decoder for
 * card statement spreadsheets and scrolling app screenshots.
 */
object TdayOcrHelper {
    private const val MAX_WIDTH = 2800
    private const val UPSCALE_THRESHOLD_WIDTH = 900
    private const val TILE_HEIGHT = 3200
    private const val TILE_OVERLAP = 160

    fun decodeTextBytes(bytes: ByteArray): String {
        if (bytes.isEmpty()) return ""
        // UTF-8 BOM
        if (bytes.size >= 3 &&
            bytes[0] == 0xEF.toByte() &&
            bytes[1] == 0xBB.toByte() &&
            bytes[2] == 0xBF.toByte()
        ) {
            return String(bytes, 3, bytes.size - 3, Charsets.UTF_8)
        }
        // UTF-16LE BOM
        if (bytes.size >= 2 &&
            bytes[0] == 0xFF.toByte() &&
            bytes[1] == 0xFE.toByte()
        ) {
            return String(bytes, 2, bytes.size - 2, Charsets.UTF_16LE)
        }
        // UTF-16BE BOM
        if (bytes.size >= 2 &&
            bytes[0] == 0xFE.toByte() &&
            bytes[1] == 0xFF.toByte()
        ) {
            return String(bytes, 2, bytes.size - 2, Charsets.UTF_16BE)
        }
        // Try strict UTF-8
        try {
            val decoder = Charsets.UTF_8.newDecoder()
                .onMalformedInput(CodingErrorAction.REPORT)
                .onUnmappableCharacter(CodingErrorAction.REPORT)
            return decoder.decode(ByteBuffer.wrap(bytes)).toString()
        } catch (_: Exception) {
            // Fall through to MS949 / EUC-KR
        }
        return try {
            String(bytes, Charset.forName("x-windows-949"))
        } catch (_: Exception) {
            String(bytes, Charsets.UTF_8)
        }
    }

    suspend fun recognizeImageBytes(bytes: ByteArray): Map<String, Any> {
        if (bytes.isEmpty()) {
            return mapOf("width" to 0, "height" to 0, "lines" to emptyList<Map<String, Any>>())
        }

        val decoded = decodeOrientedBitmap(bytes)
            ?: throw IllegalArgumentException("이미지를 디코딩할 수 없습니다.")

        val prepared = if (decoded.width < UPSCALE_THRESHOLD_WIDTH) {
            val scale = min(2.0, MAX_WIDTH.toDouble() / decoded.width.toDouble())
            val targetW = max(1, (decoded.width * scale).roundToInt())
            val targetH = max(1, (decoded.height * scale).roundToInt())
            val scaled = Bitmap.createScaledBitmap(decoded, targetW, targetH, true)
            if (scaled !== decoded) decoded.recycle()
            scaled
        } else {
            decoded
        }

        val recognizer = TextRecognition.getClient(
            KoreanTextRecognizerOptions.Builder().build()
        )
        val linesOut = mutableListOf<Map<String, Any>>()
        try {
            val fullW = prepared.width
            val fullH = prepared.height
            val step = max(1, TILE_HEIGHT - TILE_OVERLAP)
            var tileY = 0
            var prevTileBottom = 0

            while (tileY < fullH) {
                val actualH = min(TILE_HEIGHT, fullH - tileY)
                if (actualH <= 0) break
                val tileBottom = tileY + actualH
                val isLastTile = tileBottom >= fullH

                val tileBitmap = Bitmap.createBitmap(prepared, 0, tileY, fullW, actualH)
                try {
                    val result = processTile(recognizer, tileBitmap)
                    for (block in result.textBlocks) {
                        for (line in block.lines) {
                            val box = line.boundingBox ?: continue
                            val minY = box.top + tileY
                            val maxB = box.bottom + tileY
                            val centerY = (minY + maxB) * 0.5

                            if (tileY > 0 && centerY < tileY + TILE_OVERLAP * 0.5) continue
                            if (!isLastTile && maxB >= tileBottom - 4) continue
                            if (tileY > 0 && prevTileBottom > 0 &&
                                minY < prevTileBottom &&
                                centerY < prevTileBottom - TILE_OVERLAP * 0.5
                            ) {
                                continue
                            }

                            val words = line.elements.mapNotNull { el ->
                                val eb = el.boundingBox ?: return@mapNotNull null
                                mapOf(
                                    "text" to el.text,
                                    "left" to eb.left.toDouble(),
                                    "top" to (eb.top + tileY).toDouble(),
                                    "width" to eb.width().toDouble(),
                                    "height" to eb.height().toDouble(),
                                )
                            }

                            linesOut.add(
                                mapOf(
                                    "text" to line.text,
                                    "left" to box.left.toDouble(),
                                    "top" to minY.toDouble(),
                                    "width" to box.width().toDouble(),
                                    "height" to box.height().toDouble(),
                                    "words" to words,
                                )
                            )
                        }
                    }
                } finally {
                    if (tileBitmap !== prepared) tileBitmap.recycle()
                }

                prevTileBottom = tileBottom
                if (isLastTile) break
                tileY += step
            }

            return mapOf(
                "width" to fullW,
                "height" to fullH,
                "lines" to linesOut,
            )
        } finally {
            recognizer.close()
            if (!prepared.isRecycled) prepared.recycle()
        }
    }

    private suspend fun processTile(
        recognizer: com.google.mlkit.vision.text.TextRecognizer,
        bitmap: Bitmap,
    ): Text = suspendCancellableCoroutine { cont ->
        val input = InputImage.fromBitmap(bitmap, 0)
        recognizer.process(input)
            .addOnSuccessListener { text ->
                if (cont.isActive) cont.resume(text)
            }
            .addOnFailureListener { ex ->
                if (cont.isActive) cont.resumeWithException(ex)
            }
    }

    private fun decodeOrientedBitmap(bytes: ByteArray): Bitmap? {
        val boundsOpts = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        BitmapFactory.decodeByteArray(bytes, 0, bytes.size, boundsOpts)
        if (boundsOpts.outWidth <= 0 || boundsOpts.outHeight <= 0) return null

        var sampleSize = 1
        while (boundsOpts.outWidth / sampleSize > MAX_WIDTH) {
            sampleSize *= 2
        }

        val decodeOpts = BitmapFactory.Options().apply {
            inSampleSize = sampleSize
            inPreferredConfig = Bitmap.Config.ARGB_8888
        }
        val bitmap = BitmapFactory.decodeByteArray(bytes, 0, bytes.size, decodeOpts)
            ?: return null

        val orientation = try {
            ExifInterface(ByteArrayInputStream(bytes)).getAttributeInt(
                ExifInterface.TAG_ORIENTATION,
                ExifInterface.ORIENTATION_NORMAL,
            )
        } catch (_: Exception) {
            ExifInterface.ORIENTATION_NORMAL
        }

        val matrix = Matrix()
        when (orientation) {
            ExifInterface.ORIENTATION_ROTATE_90 -> matrix.postRotate(90f)
            ExifInterface.ORIENTATION_ROTATE_180 -> matrix.postRotate(180f)
            ExifInterface.ORIENTATION_ROTATE_270 -> matrix.postRotate(270f)
            else -> return bitmap
        }

        val rotated = Bitmap.createBitmap(bitmap, 0, 0, bitmap.width, bitmap.height, matrix, true)
        if (rotated !== bitmap) bitmap.recycle()
        return rotated
    }
}
