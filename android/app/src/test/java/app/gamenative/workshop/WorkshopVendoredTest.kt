package app.gamenative.workshop

import org.junit.Assert.assertEquals
import org.junit.Test

class WorkshopVendoredTest {
    @Test
    fun parseEnabledIdsSkipsInvalidEntries() {
        assertEquals(setOf(1L, 2L, 3L), WorkshopManager.parseEnabledIds("1, 2,x,3"))
        assertEquals(emptySet<Long>(), WorkshopManager.parseEnabledIds(null))
    }
}
