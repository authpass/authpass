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
}
