package design.codeux.authpass

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class PickerGrantTest {
    private val grant = PickerGrant(generation = 4, expires = LockPolicy(reuse = 60).pickerDeadline(1000))

    @Test
    fun usesTheOriginalFillTimeEvenWhenTeardownIsDelayed() {
        assertTrue(grant.accepts(4, 60000, foreground = false, launchers = 0))
        assertFalse(grant.accepts(4, 61000, foreground = false, launchers = 0))
    }

    @Test
    fun rejectsRevocationOrAnotherRequestBeforeDetach() {
        assertFalse(grant.accepts(5, 1001, foreground = false, launchers = 0))
    }

    @Test
    fun aFileChangeOrLauncherVisitDuringTeardownPermanentlyRevokesTheGrant() {
        assertTrue(grant.accepts(4, 1001, foreground = false, launchers = 1))
        grant.revoke()
        assertFalse(grant.accepts(4, 1002, foreground = false, launchers = 1))
    }

    @Test
    fun permitsOneBackgroundLauncherButNeverCompetingOwners() {
        assertTrue(grant.accepts(4, 1001, foreground = false, launchers = 1))
        assertFalse(grant.accepts(4, 1001, foreground = true, launchers = 1))
        assertFalse(grant.accepts(4, 1001, foreground = false, launchers = 2))
    }
}
