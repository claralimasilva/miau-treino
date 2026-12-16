package com.clara.miautreino

import org.junit.Assert.*
import org.junit.Test

class WidgetSessionOwnershipTest {
    @Test fun backgroundRequiresExplicitHandoff() {
        val owner = WidgetSessionOwnership()
        assertTrue(owner.canWrite())
        owner.attach()
        assertFalse(owner.canWrite())
        assertFalse(owner.yieldSession())
        owner.pause()
        assertFalse(owner.canWrite())
        assertTrue(owner.yieldSession())
        assertTrue(owner.canWrite())
        owner.resume()
        assertFalse(owner.canWrite())
        assertFalse(owner.yieldSession())
        owner.pause()
        assertFalse(owner.canWrite())
    }

    @Test fun engineDeathAllowsPersistedSessionActions() {
        val owner = WidgetSessionOwnership()
        owner.attach()
        owner.pause()
        owner.detach()
        assertTrue(owner.canWrite())
        owner.attach()
        assertFalse(owner.canWrite())
    }
}
