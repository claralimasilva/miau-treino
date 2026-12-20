package com.clara.miautreino

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class AndroidUpdateManifestSourceTest {
    @Test fun numericVersionOrdering() {
        assertTrue(newerManifestTag("v1.0.10", "v1.0.9"))
        assertFalse(newerManifestTag("v1.0.9", "v1.0.10"))
        assertFalse(newerManifestTag("v1.0.10", "v1.0.10"))
    }

    @Test fun serverBackoff() {
        val now = 1000000L
        assertEquals(now + 120000L, updateRetryAt(now, "120", null))
        assertEquals(2000000L, updateRetryAt(now, "1", "2000"))
        assertEquals(now + 60000L, updateRetryAt(now, null, null))
    }
}
