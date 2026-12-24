package design.codeux.authpass

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WebUsernameTest {
    @Test
    fun requiresAnExactSignalOnAnUnclassifiedTextInput() {
        assertTrue(webUsernameCandidate(null, emptySet(), listOf("Username"), null))
        assertTrue(webUsernameCandidate("text", setOf(""), listOf("login", "username"), "UNKNOWN_TYPE"))
        assertTrue(webUsernameCandidate("text", emptySet(), emptyList(), "USERNAME"))
        assertTrue(webUsernameCandidate("text", setOf("off"), listOf("username"), null))
        assertFalse(webUsernameCandidate("text", setOf("off"), listOf("search"), null))
        assertFalse(webUsernameCandidate("text", emptySet(), listOf("username hint"), null))
        assertFalse(webUsernameCandidate("text", emptySet(), listOf("newUsername"), null))
        assertFalse(webUsernameCandidate("text", emptySet(), emptyList(), null))
    }

    @Test
    fun conflictingMetadataOverridesTheName() {
        val names = listOf("username")
        for (role in listOf("one-time-code", "email", "new-password", "current-password")) {
            assertFalse(webUsernameCandidate("text", setOf(role), names, "USERNAME"))
        }
        for (type in listOf("password", "hidden", "email", "search", "tel")) {
            assertFalse(webUsernameCandidate(type, emptySet(), names, "USERNAME"))
        }
        assertFalse(webUsernameCandidate("text", emptySet(), names, "EMAIL_ADDRESS"))
    }
}
