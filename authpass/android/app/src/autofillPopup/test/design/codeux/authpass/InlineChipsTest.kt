package design.codeux.authpass

import org.junit.Assert.assertEquals
import org.junit.Test

class InlineChipsTest {
    @Test
    fun keepsSearchWhenTheKeyboardHasNoRoomForEveryRow() {
        assertEquals(listOf(0, 1, 2), inlineRows(3, 5))
        assertEquals(listOf(0, 1, 2), inlineRows(3, 3))
        assertEquals(listOf(0, 2), inlineRows(3, 2))
        assertEquals(listOf(2), inlineRows(3, 1))
        assertEquals(listOf(0), inlineRows(1, 1))
    }

    @Test
    fun usesTheDropdownWithoutRoom() {
        assertEquals(emptyList<Int>(), inlineRows(3, 0))
        assertEquals(emptyList<Int>(), inlineRows(0, 3))
    }

    @Test
    fun keepsTheUsernameApartFromTheTitle() {
        assertEquals("Trail" to "w•••", chipText("Trail · w•••"))
        assertEquals("Trail · Club" to "w•••", chipText("Trail · Club · w•••"))
        assertEquals("Search AuthPass" to null, chipText("Search AuthPass"))
        assertEquals(" · w•••" to null, chipText(" · w•••"))
        assertEquals("Trail" to "w••• (2)", chipText("Trail · w••• (2)"))
        assertEquals("Trail" to "(2)", chipText("Trail (2)"))
        assertEquals("Trail (old)" to null, chipText("Trail (old)"))
    }

    @Test
    fun aLongTitleLeavesRoomForWhatFollows() {
        val title = "A very long title for a login"
        val short = "A very long…for a login"
        assertEquals(
            listOf(short to "(1)", short to "(2)", "Search AuthPass" to null),
            chipTexts(listOf("$title (1)", "$title (2)", "Search AuthPass")),
        )
        assertEquals(listOf(short to "w•••"), chipTexts(listOf("$title · w•••")))
        // Nothing follows here.
        assertEquals(listOf(title to null), chipTexts(listOf(title)))
        val fits = "x".repeat(24)
        assertEquals(listOf(fits to "(1)"), chipTexts(listOf("$fits (1)")))
        // Never half of an emoji.
        val emoji = "🔑".repeat(30)
        assertEquals("🔑".repeat(12) + "…" + "🔑".repeat(11), chipTexts(listOf("$emoji (1)")).single().first)
    }

    @Test
    fun shorterTitlesNeverLookTheSame() {
        for (other in listOf("a•••", "h•••")) {
            val labels = listOf("our-big-company-live.example.com · a•••", "our-big-company-test.example.com · $other")
            assertEquals(labels.map(::chipText), chipTexts(labels))
        }
    }
}
