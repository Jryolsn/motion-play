package com.motionplay.phone

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class TvSelectorTest {
    @Test
    fun twoAlternatingSendersStayOnTheFirst() {
        val s = TvSelector<String>(5_000)
        assertEquals("a", s.heard("a", 1_000))
        var t = 1_500L
        while (t < 20_000) {
            assertNull(s.heard("b", t))
            assertNull(s.heard("a", t + 500))
            t += 1_000
        }
        assertEquals("a", s.current)
    }

    @Test
    fun movesOverWhenTheCurrentGoesSilent() {
        val s = TvSelector<String>(5_000)
        s.heard("a", 1_000)
        assertNull(s.heard("b", 5_900))
        assertEquals("b", s.heard("b", 6_000))
        assertEquals("b", s.current)
    }

    @Test
    fun manualAddressWinsUntilCleared() {
        val s = TvSelector<String>(5_000)
        s.heard("a", 1_000)
        s.choose("typed", manual = true, now = 2_000)
        assertNull(s.heard("a", 30_000))
        assertEquals("typed", s.current)
        s.clearManual()
        assertEquals("a", s.heard("a", 31_000))
    }

    @Test
    fun savedTargetGetsAGracePeriod() {
        val s = TvSelector<String>(5_000)
        s.choose("saved", manual = false, now = 1_000)
        assertNull(s.heard("other", 1_200))
        assertEquals("other", s.heard("other", 6_100))
    }

    @Test
    fun recentListsNewestFirst() {
        val s = TvSelector<String>(5_000)
        s.heard("a", 1_000)
        s.heard("b", 2_000)
        assertEquals(listOf("b", "a"), s.recent(3_000))
        assertEquals(listOf("b"), s.recent(6_500))
    }
}
