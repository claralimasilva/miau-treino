package com.clara.miautreino

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertNull
import org.junit.Assert.assertTrue
import org.junit.Test

class GymiauNoticePolicyTest {
    private val id = "12345678-1234-1234-1234-123456789ABC"

    @Test
    fun publishesOnlySupportedKindsWithPrivateCopy() {
        val base = mapOf("id" to id, "actorName" to "Bia", "caption" to "Treino concluído!")
        val post = GymiauNoticePolicy.parse(base + ("kind" to "post"))!!
        assertEquals(id.lowercase(), post.id)
        assertEquals("Nova publicação no GymCats", post.title)
        assertEquals("Bia: Treino concluído!", post.text)
        assertEquals("Bia comentou na sua publicação.", GymiauNoticePolicy.parse(base + ("kind" to "comment"))!!.text)
        assertEquals("Bia reagiu à sua publicação.", GymiauNoticePolicy.parse(base + ("kind" to "reaction"))!!.text)
        assertNull(GymiauNoticePolicy.parse(base + ("kind" to "other")))
        assertNull(GymiauNoticePolicy.parse(base + mapOf("id" to "invalid", "kind" to "post")))
        assertEquals("GymCats", GymiauNoticePolicy.PUBLIC_TITLE)
        assertTrue(GymiauNoticePolicy.PUBLIC_TEXT.contains("GymCats"))
        val publicCopy = GymiauNoticePolicy.PUBLIC_TITLE + GymiauNoticePolicy.PUBLIC_TEXT
        assertFalse(publicCopy.contains("Bia"))
        assertFalse(publicCopy.contains("Treino concluído"))
    }

    @Test
    fun foldsControlCharactersAndDoesNotSplitEmoji() {
        val text = GymiauNoticePolicy.parse(
            mapOf("id" to id, "kind" to "post", "actorName" to " Bia\n ",
                "caption" to " Treino\r\n" + "🐱".repeat(200)),
        )!!.text
        assertTrue(text.startsWith("Bia: Treino 🐱"))
        assertTrue(text.endsWith("🐱…"))
        assertFalse(text.contains("\n"))
    }

    @Test
    fun dedupeRemembersRecentIdsWithABoundedLedger() {
        val previous = (1..160).map(Int::toString)
        val result = GymiauNoticePolicy.remember(previous, listOf("159", "161", "162"))
        assertEquals(160, result.size)
        assertEquals("3", result.first())
        assertEquals(listOf("161", "162"), result.takeLast(2))
        assertEquals(result.size, result.distinct().size)
    }
}
