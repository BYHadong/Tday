package com.byhadong.tday.wear

import com.byhadong.tday.wear.crypto.WatchCryptoManager
import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test

class EnvelopeHeaderTest {

    @Test
    fun buildsAndParsesVersionedEnvelopeHeader() {
        val iv = ByteArray(12) { (it + 1).toByte() }
        val ciphertextAndTag = ByteArray(32) { (it + 10).toByte() }

        val envelope = WatchCryptoManager.buildEnvelope(
            keyVersion = 2,
            iv = iv,
            ciphertextWithTag = ciphertextAndTag,
        )
        val parsed = WatchCryptoManager.parseEnvelope(envelope)

        assertEquals(WatchCryptoManager.FORMAT_VERSION, parsed.header.formatVersion)
        assertEquals(2, parsed.header.keyVersion)
        assertArrayEquals(iv, parsed.header.iv)
        assertArrayEquals(ciphertextAndTag, parsed.ciphertextWithTag)
        assertEquals("tday_watch_audio_master_v1", WatchCryptoManager.keyAliasForVersion(1))
        assertEquals("tday_watch_audio_master_v2", WatchCryptoManager.keyAliasForVersion(2))
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsInvalidMagic() {
        val iv = ByteArray(12)
        val payload = ByteArray(20)
        val envelope = WatchCryptoManager.buildEnvelope(1, iv, payload)
        envelope[0] = 'X'.code.toByte()
        WatchCryptoManager.parseEnvelope(envelope)
    }
}
