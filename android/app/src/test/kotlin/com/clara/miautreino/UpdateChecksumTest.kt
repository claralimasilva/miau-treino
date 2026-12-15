package com.clara.miautreino

import org.junit.Assert.assertEquals
import org.junit.Test
import java.io.ByteArrayInputStream

class UpdateChecksumTest {
    private val expected = "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad"

    @Test fun validatesGeneratedReleaseChecksum() {
        assertEquals(expected, parseUpdateChecksum("$expected  build/app/outputs/flutter-apk/miau-treino.apk\n"))
        assertEquals(expected, sha256Stream(ByteArrayInputStream("abc".toByteArray())))
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsOtherFile() {
        parseUpdateChecksum("$expected  other.apk")
    }

    @Test(expected = IllegalArgumentException::class)
    fun rejectsMalformedChecksum() {
        parseUpdateChecksum("not-a-hash  miau-treino.apk")
    }
}
