package com.motionplay.phone

import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class StallDetectorTest {
    private fun feed(d: StallDetector, from: Long, to: Long, answer: Boolean) {
        var t = from
        while (t <= to) {
            d.submitted(t)
            if (answer) d.answered()
            t += 33
        }
    }

    @Test
    fun answeredInTimeNeverStalls() {
        val d = StallDetector(3_000)
        feed(d, 1_000, 20_000, answer = true)
        assertFalse(d.stalled(20_010))
    }

    @Test
    fun neverAnsweredStallsAfterTimeout() {
        val d = StallDetector(3_000)
        feed(d, 1_000, 3_900, answer = false)
        assertFalse(d.stalled(3_950))
        feed(d, 3_933, 4_100, answer = false)
        assertTrue(d.stalled(4_100))
    }

    @Test
    fun resetClears() {
        val d = StallDetector(3_000)
        feed(d, 1_000, 5_000, answer = false)
        assertTrue(d.stalled(5_000))
        d.reset()
        assertFalse(d.stalled(5_000))
    }

    @Test
    fun gapInFramesRestartsTheWait() {
        val d = StallDetector(3_000)
        // One dropped frame, then the camera pauses for 10 s.
        d.submitted(1_000)
        d.submitted(11_000)
        assertFalse(d.stalled(11_000))
        feed(d, 11_033, 13_000, answer = true)
        assertFalse(d.stalled(13_000))
    }
}
