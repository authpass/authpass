package design.codeux.authpass

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class ShownRowsTest {
    private val shown = ShownRows<String>()

    @Test
    fun remembersTheLoginOfARowForTenMinutes() {
        shown.add("form", mapOf("account" to "hash", "search" to null), 1000)
        assertEquals("form", shown.find("account", 1000)?.plan)
        assertEquals("hash", shown.find("account", 600_999)?.login)
        assertNull(shown.find("account", 601_000)?.login)
        assertEquals("form", shown.find("account", 601_000)?.plan)
        assertEquals("form", shown.find("search", 1000)?.plan)
        assertNull(shown.find("search", 1000)?.login)
    }

    @Test
    fun keepsTheRowsButNotTheLoginsWhenTheScreenTurnsOff() {
        shown.add("form", mapOf("account" to "hash"), 0)
        shown.forgetLogins()
        assertEquals("form", shown.find("account", 1)?.plan)
        assertNull(shown.find("account", 1)?.login)
    }

    @Test
    fun knowsTheLastFourRequests() {
        for (index in 1..5) shown.add("form $index", mapOf("row $index" to "hash $index"), 0)
        assertNull(shown.find("row 1", 1))
        assertEquals("hash 2", shown.find("row 2", 1)?.login)
        assertEquals("hash 5", shown.find("row 5", 1)?.login)
    }

    @Test
    fun knowsNothingAboutOtherTokens() {
        shown.add("form", mapOf("account" to "hash"), 0)
        assertNull(shown.find("forged", 1))
        assertNull(shown.find(null, 1))
    }
}
