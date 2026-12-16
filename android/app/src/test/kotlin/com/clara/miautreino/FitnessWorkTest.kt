package com.clara.miautreino

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNotEquals
import org.junit.Test

class FitnessWorkTest {
    @Test fun stableSessionIdentityIsAccountAndOriginScoped() {
        val a = FitnessWork.key("account-a", "samsung", "session")
        assertEquals(64, a.length)
        assertEquals(a, FitnessWork.key("account-a", "samsung", "session"))
        assertNotEquals(a, FitnessWork.key("account-b", "samsung", "session"))
        assertNotEquals(a, FitnessWork.key("account-a", "other", "session"))
        assertNotEquals(a, FitnessWork.key("account-a", "samsung", "other"))
    }
}
