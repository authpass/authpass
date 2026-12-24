package design.codeux.authpass

import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class KeyguardRetryTest {
    private var elapsed = 11L
    private var current = UnlockState.KEYGUARD
    private var cancelled = false
    private val replies = mutableListOf<Boolean>()
    private var next: Runnable? = null

    private fun start() = awaitKeyguard(
        state = { current },
        elapsed = { elapsed },
        cancelled = { cancelled },
        schedule = { delay, task ->
            check(next == null && delay > 0)
            elapsed += delay
            next = task
        },
        finish = { replies.add(it) },
    )

    private fun tick() {
        val task = checkNotNull(next)
        next = null
        task.run()
    }

    @Test
    fun readyAndLockedDevicesDoNotWait() {
        current = UnlockState.READY
        start()
        current = UnlockState.BLOCKED
        start()
        assertEquals(listOf(true, false), replies)
        assertTrue(next == null)
    }

    @Test
    fun slowFormInspectionDoesNotSuppressAnImmediatelyAvailableFallback() {
        elapsed = 1100
        current = UnlockState.READY
        start()
        assertEquals(listOf(true), replies)
        assertTrue(next == null)
    }

    @Test
    fun slowFormInspectionDoesNotStartANewKeyguardBudget() {
        elapsed = 1100
        start()
        assertEquals(listOf(false), replies)
        assertTrue(next == null)
    }

    @Test
    fun a54ResumesTheFormBeforeTheKeyguardDisappears() {
        start()
        while (elapsed < 220) tick()
        assertTrue(replies.isEmpty())
        current = UnlockState.READY
        tick()
        assertEquals(listOf(true), replies)
        assertTrue(next == null)
    }

    @Test
    fun anotherLockOrSupersedingRequestEndsTheWait() {
        start()
        current = UnlockState.BLOCKED
        tick()
        assertEquals(listOf(false), replies)
        assertTrue(next == null)
    }

    @Test
    fun cancellationSuppressesTheReplyEvenIfReady() {
        start()
        cancelled = true
        current = UnlockState.READY
        tick()
        assertTrue(replies.isEmpty())
        assertTrue(next == null)
    }

    @Test
    fun aSlowKeyguardCanOutlastTheVaultLookupBudget() {
        start()
        elapsed = 430
        current = UnlockState.READY
        tick()
        assertEquals(listOf(true), replies)
    }

    @Test
    fun theKeyguardBudgetIncludesTimeAlreadySpent() {
        elapsed = 991
        start()
        assertEquals(1000L, elapsed)
        current = UnlockState.READY
        tick()
        assertEquals(listOf(false), replies)
        assertTrue(next == null)
    }
}
