package design.codeux.authpass

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class RowTapTest {
    private fun request(busy: Boolean = false, open: Boolean = true) =
        RowRequest("form", busy, open)

    @Test
    fun continuesARunningRequestOnlyForItsForm() {
        assertEquals(RowTap.CONTINUE, RowTap.of(request(), "form", "form"))
        assertEquals(RowTap.IGNORE, RowTap.of(request(), "form", "other"))
        assertEquals(RowTap.IGNORE, RowTap.of(request(), "form", null))
    }

    @Test
    fun ignoresASecondTapWhileAWindowIsOpen() {
        assertEquals(RowTap.IGNORE, RowTap.of(request(busy = true), "form", "form"))
        assertEquals(RowTap.IGNORE, RowTap.of(request(busy = true, open = false), "form", "form"))
    }

    @Test
    fun treatsAUsedOrReplacedRowAsOldOnlyForItsForm() {
        for (request in listOf(request(open = false), null)) {
            assertEquals(RowTap.OLD, RowTap.of(request, "form", "form"))
            assertEquals(RowTap.IGNORE, RowTap.of(request, "form", "other"))
            assertEquals(RowTap.IGNORE, RowTap.of(request, "form", null))
        }
    }

    @Test
    fun ignoresUnknownRows() {
        assertEquals(RowTap.IGNORE, RowTap.of(null, null, "form"))
        assertEquals(RowTap.IGNORE, RowTap.of<String>(null, null, null))
    }

    @Test
    fun letsOnlyTheReplyOrTheTimeoutGoOn() {
        val first = FirstReply { false }
        assertTrue(first.claim())
        assertFalse(first.claim())
    }

    @Test
    fun aTimeoutDoesNothingAfterTheWindowWasClosed() {
        var closed = false
        val first = FirstReply { closed }
        closed = true
        assertFalse(first.claim())
    }
}
