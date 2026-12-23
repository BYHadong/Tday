package com.byhadong.tday.wear.crypto

import android.security.keystore.KeyGenParameterSpec
import android.security.keystore.KeyProperties
import java.io.File
import java.io.RandomAccessFile
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.security.KeyStore
import java.security.MessageDigest
import javax.crypto.Cipher
import javax.crypto.KeyGenerator
import javax.crypto.SecretKey
import javax.crypto.spec.GCMParameterSpec

/**
 * Self-describing encrypted chunk envelope header:
 * [Magic: 4B "TDAY"] [FormatVersion: 1B] [KeyVersion: 4B BE] [IvLen: 1B = 12] [IV: 12B] [Ciphertext + 16B GCM Tag]
 */
data class ChunkEnvelopeHeader(
    val formatVersion: Int,
    val keyVersion: Int,
    val iv: ByteArray,
) {
    override fun equals(other: Any?): Boolean {
        if (this === other) return true
        if (other !is ChunkEnvelopeHeader) return false
        return formatVersion == other.formatVersion &&
            keyVersion == other.keyVersion &&
            iv.contentEquals(other.iv)
    }

    override fun hashCode(): Int {
        var result = formatVersion
        result = 31 * result + keyVersion
        result = 31 * result + iv.contentHashCode()
        return result
    }
}

data class ParsedChunkEnvelope(
    val header: ChunkEnvelopeHeader,
    val ciphertextWithTag: ByteArray,
)

data class SealedChunkInfo(
    val envelopeSha256: String,
    val audioSha256: String,
    val audioByteSize: Long,
)

/**
 * Pure JVM envelope codec + AndroidKeyStore AES/GCM/NoPadding (256-bit) sealer.
 * Versioned alias pattern: tday_watch_audio_master_v{keyVersion}.
 */
class WatchCryptoManager(
    val activeKeyVersion: Int = CURRENT_KEY_VERSION,
) {
    fun sealBytes(plaintext: ByteArray): ByteArray {
        val cipher = Cipher.getInstance(TRANSFORMATION)
        val key = getOrCreateMasterKey(activeKeyVersion)
        cipher.init(Cipher.ENCRYPT_MODE, key)
        val iv = cipher.iv
        require(iv.size == GCM_IV_LENGTH_BYTES) {
            "Unexpected GCM IV length: ${iv.size}"
        }
        val ciphertextWithTag = cipher.doFinal(plaintext)
        return buildEnvelope(
            keyVersion = activeKeyVersion,
            iv = iv,
            ciphertextWithTag = ciphertextWithTag,
        )
    }

    fun unsealBytes(envelopeBytes: ByteArray): ByteArray {
        val parsed = parseEnvelope(envelopeBytes)
        val key = getOrCreateMasterKey(parsed.header.keyVersion)
        val cipher = Cipher.getInstance(TRANSFORMATION)
        val spec = GCMParameterSpec(GCM_TAG_LENGTH_BITS, parsed.header.iv)
        cipher.init(Cipher.DECRYPT_MODE, key, spec)
        return cipher.doFinal(parsed.ciphertextWithTag)
    }

    fun sealFile(rawInputFile: File, encryptedOutputFile: File): String =
        sealFileWithMetadata(rawInputFile, encryptedOutputFile).envelopeSha256

    fun sealFileWithMetadata(rawInputFile: File, encryptedOutputFile: File): SealedChunkInfo {
        val plaintext = rawInputFile.readBytes()
        val audioSha256 = sha256Hex(plaintext)
        val audioByteSize = plaintext.size.toLong()
        val sealed = sealBytes(plaintext)
        plaintext.fill(0)
        encryptedOutputFile.parentFile?.mkdirs()
        encryptedOutputFile.writeBytes(sealed)
        zeroWipeFile(rawInputFile)
        return SealedChunkInfo(
            envelopeSha256 = sha256Hex(sealed),
            audioSha256 = audioSha256,
            audioByteSize = audioByteSize,
        )
    }

    private fun getOrCreateMasterKey(keyVersion: Int): SecretKey {
        val alias = keyAliasForVersion(keyVersion)
        val keyStore = KeyStore.getInstance(ANDROID_KEYSTORE).apply { load(null) }
        val existing = keyStore.getKey(alias, null) as? SecretKey
        if (existing != null) return existing

        val generator = KeyGenerator.getInstance(KeyProperties.KEY_ALGORITHM_AES, ANDROID_KEYSTORE)
        val spec = KeyGenParameterSpec.Builder(
            alias,
            KeyProperties.PURPOSE_ENCRYPT or KeyProperties.PURPOSE_DECRYPT,
        )
            .setBlockModes(KeyProperties.BLOCK_MODE_GCM)
            .setEncryptionPaddings(KeyProperties.ENCRYPTION_PADDING_NONE)
            .setKeySize(256)
            .setRandomizedEncryptionRequired(true)
            .build()
        generator.init(spec)
        return generator.generateKey()
    }

    companion object {
        const val ANDROID_KEYSTORE = "AndroidKeyStore"
        const val TRANSFORMATION = "AES/GCM/NoPadding"
        const val CURRENT_KEY_VERSION = 1
        const val FORMAT_VERSION = 1
        const val GCM_IV_LENGTH_BYTES = 12
        const val GCM_TAG_LENGTH_BITS = 128
        const val GCM_TAG_LENGTH_BYTES = 16
        const val HEADER_FIXED_SIZE_BYTES = 4 + 1 + 4 + 1 // magic + fmt + keyVersion + ivLen
        val MAGIC_BYTES = byteArrayOf('T'.code.toByte(), 'D'.code.toByte(), 'A'.code.toByte(), 'Y'.code.toByte())

        fun keyAliasForVersion(keyVersion: Int): String =
            "tday_watch_audio_master_v$keyVersion"

        fun buildEnvelope(
            keyVersion: Int,
            iv: ByteArray,
            ciphertextWithTag: ByteArray,
            formatVersion: Int = FORMAT_VERSION,
        ): ByteArray {
            require(keyVersion >= 1) { "keyVersion must be >= 1" }
            require(iv.size == GCM_IV_LENGTH_BYTES) { "IV must be 12 bytes" }
            require(ciphertextWithTag.size >= GCM_TAG_LENGTH_BYTES) {
                "Ciphertext must include 16-byte GCM tag"
            }
            val buffer = ByteBuffer.allocate(HEADER_FIXED_SIZE_BYTES + iv.size + ciphertextWithTag.size)
                .order(ByteOrder.BIG_ENDIAN)
            buffer.put(MAGIC_BYTES)
            buffer.put(formatVersion.toByte())
            buffer.putInt(keyVersion)
            buffer.put(iv.size.toByte())
            buffer.put(iv)
            buffer.put(ciphertextWithTag)
            return buffer.array()
        }

        fun parseEnvelope(envelopeBytes: ByteArray): ParsedChunkEnvelope {
            require(envelopeBytes.size > HEADER_FIXED_SIZE_BYTES + GCM_IV_LENGTH_BYTES + GCM_TAG_LENGTH_BYTES) {
                "Envelope too short: ${envelopeBytes.size}"
            }
            val buffer = ByteBuffer.wrap(envelopeBytes).order(ByteOrder.BIG_ENDIAN)
            val magic = ByteArray(4)
            buffer.get(magic)
            require(magic.contentEquals(MAGIC_BYTES)) {
                "Invalid envelope magic"
            }
            val formatVersion = buffer.get().toInt() and 0xFF
            require(formatVersion == FORMAT_VERSION) {
                "Unsupported envelope formatVersion: $formatVersion"
            }
            val keyVersion = buffer.getInt()
            require(keyVersion >= 1) { "Invalid keyVersion: $keyVersion" }
            val ivLen = buffer.get().toInt() and 0xFF
            require(ivLen == GCM_IV_LENGTH_BYTES) {
                "Invalid IV length: $ivLen"
            }
            val iv = ByteArray(ivLen)
            buffer.get(iv)
            val remaining = ByteArray(buffer.remaining())
            buffer.get(remaining)
            require(remaining.size >= GCM_TAG_LENGTH_BYTES) {
                "Missing GCM tag"
            }
            return ParsedChunkEnvelope(
                header = ChunkEnvelopeHeader(
                    formatVersion = formatVersion,
                    keyVersion = keyVersion,
                    iv = iv,
                ),
                ciphertextWithTag = remaining,
            )
        }

        fun sha256Hex(bytes: ByteArray): String {
            val digest = MessageDigest.getInstance("SHA-256").digest(bytes)
            return digest.joinToString("") { "%02x".format(it) }
        }

        /**
         * Overwrites file contents with zeros before unlinking (used on forceRevoke / key wipe).
         */
        fun zeroWipeFile(file: File): Boolean {
            if (!file.exists()) return true
            return try {
                val len = file.length()
                if (len > 0L) {
                    RandomAccessFile(file, "rw").use { raf ->
                        val zeros = ByteArray(minOf(len, 8192L).toInt())
                        var remaining = len
                        raf.seek(0L)
                        while (remaining > 0L) {
                            val toWrite = minOf(remaining, zeros.size.toLong()).toInt()
                            raf.write(zeros, 0, toWrite)
                            remaining -= toWrite
                        }
                        raf.fd.sync()
                    }
                }
                file.delete()
            } catch (_: Exception) {
                file.delete()
            }
        }
    }
}
