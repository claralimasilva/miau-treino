package com.clara.miautreino

import java.io.InputStream
import java.security.MessageDigest

internal fun parseUpdateChecksum(text: String): String {
    val match = Regex("^([a-fA-F0-9]{64})\\s+[*]?([^\\r\\n]+)$").matchEntire(text.trim())
        ?: throw IllegalArgumentException("invalid checksum")
    require(match.groupValues[2].substringAfterLast('/') == "miau-treino.apk")
    return match.groupValues[1].lowercase()
}

internal fun sha256Stream(input: InputStream): String {
    val digest = MessageDigest.getInstance("SHA-256")
    val buffer = ByteArray(65536)
    while (true) {
        val count = input.read(buffer)
        if (count < 0) break
        digest.update(buffer, 0, count)
    }
    return digest.digest().joinToString("") { "%02x".format(it.toInt() and 0xff) }
}
