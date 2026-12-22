package design.codeux.authpass

import org.junit.Assert.assertEquals
import org.junit.Test

class LookupBudgetTest {
    @Test
    fun firstLookupAndFirstAfterAGapGetExtraTimeOnlyOnce() {
        val budget = LookupBudget()
        assertEquals(500L, budget.begin(0L))
        assertEquals(300L, budget.begin(1L))
        assertEquals(300L, budget.begin(30_000L))
        assertEquals(500L, budget.begin(60_000L))
        assertEquals(300L, budget.begin(60_001L))
    }

    @Test
    fun frequentLookupsStayOnTheWarmBudgetAcrossMultipleIntervals() {
        val budget = LookupBudget()
        val start = Int.MAX_VALUE.toLong()
        assertEquals(500L, budget.begin(start))
        for (i in 1..5) {
            assertEquals(300L, budget.begin(start + i * 20_000L))
        }
    }
}
