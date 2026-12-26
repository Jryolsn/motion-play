package com.motionplay.phone

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class HandThrottleTest {
    private fun HandThrottle.run(cameraFps: Float, poseFps: Float, fromMs: Long, toMs: Long) {
        var t = fromMs
        while (t <= toMs) {
            update(cameraFps, poseFps, t)
            t += 500
        }
    }

    @Test
    fun runsEveryFrameWhilePoseKeepsUp() {
        val throttle = HandThrottle()
        throttle.run(30f, 30f, 0, 10_000)
        assertEquals(1, throttle.interval)
        assertTrue(throttle.shouldRun(7))
    }

    @Test
    fun skipsFramesWhenPoseFallsBehindAndRecoversSlowly() {
        val throttle = HandThrottle()
        throttle.run(30f, 20f, 0, 3_500)
        assertEquals(2, throttle.interval)
        assertFalse(throttle.shouldRun(3))
        throttle.run(30f, 20f, 4_000, 20_000)
        assertEquals(HandThrottle.MAX_INTERVAL, throttle.interval)
        throttle.run(30f, 30f, 20_500, 60_000)
        assertEquals(HandThrottle.MAX_INTERVAL, throttle.interval)
        throttle.run(30f, 30f, 60_500, 81_000)
        assertEquals(2, throttle.interval)
    }

    @Test
    fun slowCameraAloneDoesNotThrottle() {
        val throttle = HandThrottle()
        throttle.run(8f, 5f, 0, 10_000)
        assertEquals(1, throttle.interval)
    }

    @Test
    fun heatSlowsAndPausesHands() {
        val throttle = HandThrottle()
        throttle.heat = HandThrottle.heatFor(2)
        assertEquals(2, throttle.interval)
        throttle.heat = HandThrottle.heatFor(4)
        assertEquals(0, throttle.interval)
        assertFalse(throttle.shouldRun(0))
        throttle.heat = HandThrottle.heatFor(0)
        assertEquals(1, throttle.interval)
    }

    @Test
    fun handAgeLimitFollowsIntervalAndCameraRate() {
        assertEquals(200L, HandThrottle.maxHandAgeMs(1, 30f))
        // Every third frame at 15 fps: a new result about every 267 ms.
        assertEquals(366L, HandThrottle.maxHandAgeMs(3, 15f))
        assertEquals(500L, HandThrottle.maxHandAgeMs(3, 5f))
        assertEquals(200L, HandThrottle.maxHandAgeMs(0, 30f))
        assertEquals(200L, HandThrottle.maxHandAgeMs(2, 0f))
    }
}
