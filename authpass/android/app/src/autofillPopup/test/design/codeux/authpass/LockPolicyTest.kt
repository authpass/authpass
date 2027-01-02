package design.codeux.authpass

import org.junit.Assert.assertEquals
import org.junit.Test

class LockPolicyTest {
    @Test
    fun inactivityIncludesTheTimeAlreadySpentInTheApp() {
        val policy = LockPolicy(reuse = 60)
        val lockAt = policy.idleDeadline(1000, visible = false)
        assertEquals(301000L, lockAt)
        assertEquals(61000L, policy.reuseDeadline(1000, lockAt))
        assertEquals(lockAt, policy.reuseDeadline(286000, lockAt))
    }

    @Test
    fun reuseLastsUntilTheLockByDefault() {
        val policy = LockPolicy()
        assertEquals(true, policy.allowsReuse)
        assertEquals(301000L, policy.reuseDeadline(2000, policy.idleDeadline(1000, visible = false)))
        // Without the app, the time starts with the fill.
        assertEquals(302000L, policy.pickerDeadline(2000))
        assertEquals(Long.MAX_VALUE, LockPolicy(idle = -1).pickerDeadline(2000))
        assertEquals(2000L, LockPolicy(idle = 0).pickerDeadline(2000))
    }

    @Test
    fun neverLeavesAChosenReuseBounded() {
        val policy = LockPolicy(-1, 30)
        val deadline = policy.idleDeadline(0, visible = false)
        assertEquals(Long.MAX_VALUE, deadline)
        assertEquals(30100L, policy.reuseDeadline(100, deadline))
        assertEquals(30100L, policy.pickerDeadline(100))
    }

    @Test
    fun immediateLocksWhenHiddenAndDisablesDetachedReuse() {
        val policy = LockPolicy(0, 60)
        assertEquals(false, policy.allowsReuse)
        assertEquals(42L, policy.reuseDeadline(42, Long.MAX_VALUE))
        assertEquals(Long.MAX_VALUE, policy.idleDeadline(42, visible = true))
        assertEquals(42L, policy.idleDeadline(42, visible = false))
        assertEquals(42L, policy.pickerDeadline(42))
    }

    @Test
    fun disabledAndCappedPickerGrants() {
        assertEquals(20L, LockPolicy(reuse = 0).pickerDeadline(20))
        assertEquals(60020L, LockPolicy(60, 300).pickerDeadline(20))
    }

    @Test
    fun fastSwitchShortensAnExistingMenuWithoutExtendingItOnReturn() {
        val menu = MenuExpiry(60000)
        val policy = LockPolicy(-1, 30)
        assertEquals(true, menu.shorten(policy.reuseDeadline(200, Long.MAX_VALUE)))
        assertEquals(30200L, menu.expires)
        assertEquals(false, menu.shorten(policy.reuseDeadline(5000, Long.MAX_VALUE)))
        assertEquals(30200L, menu.expires)
    }
}
