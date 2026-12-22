package design.codeux.authpass

import org.junit.Assert.assertEquals
import org.junit.Test

class PopupDestinationsTest {
    private fun describe(saved: String) =
        Selection(0, "Trail", saved).destinations("Website", "Unknown")

    @Test
    fun distinguishesPackagesFromBareHostsEvenAfterAnotherDestination() {
        val name = "app.trail.example"
        for (prefix in listOf("", "https://club.example\n")) {
            assertEquals("$prefix$name", describe("${prefix}androidapp://$name"))
            assertEquals("${prefix}Website · $name", describe("$prefix$name"))
        }
    }

    @Test
    fun keepsSchemesAndHandlesMissingDestinations() {
        val origins = "https://club.example\nhttp://club.example:8080"
        assertEquals(origins, describe(origins))
        assertEquals("Unknown", describe(""))
    }
}
