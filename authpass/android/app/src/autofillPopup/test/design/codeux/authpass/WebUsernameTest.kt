package design.codeux.authpass

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class WebUsernameTest {
    @Test
    fun requiresAnExactSignalOnAnUnclassifiedTextInput() {
        assertTrue(webUsernameCandidate(null, emptySet(), "Username", null))
        assertTrue(webUsernameCandidate("text", setOf(""), "username", "UNKNOWN_TYPE"))
        assertTrue(webUsernameCandidate("text", emptySet(), null, "USERNAME"))
        assertFalse(webUsernameCandidate("text", emptySet(), "username hint", null))
        assertFalse(webUsernameCandidate("text", emptySet(), null, null))
    }

    @Test
    fun conflictingMetadataOverridesThePlaceholder() {
        for (role in listOf("one-time-code", "email", "off", "new-password", "current-password")) {
            assertFalse(webUsernameCandidate("text", setOf(role), "username", "USERNAME"))
        }
        for (type in listOf("password", "hidden", "email", "search", "tel")) {
            assertFalse(webUsernameCandidate(type, emptySet(), "username", "USERNAME"))
        }
        assertFalse(webUsernameCandidate("text", emptySet(), "username", "EMAIL_ADDRESS"))
    }
}
