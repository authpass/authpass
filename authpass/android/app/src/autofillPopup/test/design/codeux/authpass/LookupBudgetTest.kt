package design.codeux.authpass

import org.junit.Assert.assertEquals
import org.junit.Test

class LookupBudgetTest {
    @Test
    fun firstLookupAndFirstAfterAGapGetExtraTimeOnlyOnce() {
        val budget = LookupBudget()
        assertEquals(1_500L, budget.begin(0L, 60_000L))
        assertEquals(300L, budget.begin(1L, 60_001L))
        assertEquals(300L, budget.begin(30_000L, 90_000L))
        assertEquals(1_500L, budget.begin(60_000L, 120_000L))
        assertEquals(300L, budget.begin(60_001L, 120_001L))
    }

    @Test
    fun expiryMustBeLaterThanTheExtendedTimeout() {
        val budget = LookupBudget()
        assertEquals(300L, budget.begin(1_000L, 2_400L))
        assertEquals(300L, budget.begin(31_000L, 32_500L))
        assertEquals(1_500L, budget.begin(61_000L, 62_501L))
    }

    @Test
    fun frequentLookupsStayOnTheWarmBudgetAcrossMultipleIntervals() {
        val budget = LookupBudget()
        val start = Int.MAX_VALUE.toLong()
        assertEquals(1_500L, budget.begin(start, Long.MAX_VALUE))
        for (i in 1..5) {
            assertEquals(300L, budget.begin(start + i * 20_000L, Long.MAX_VALUE))
        }
    }
}
