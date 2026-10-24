package com.motionplay.phone

import android.os.SystemClock

/** Counts events over a sliding one-second window. Thread-safe. */
class RateMeter(private val windowMs: Long = 1_000L) {
    private val ticks = ArrayDeque<Long>()

    @Synchronized
    fun tick(now: Long = SystemClock.uptimeMillis()) {
        ticks.addLast(now)
        trim(now)
    }

    @Synchronized
    fun perSecond(now: Long = SystemClock.uptimeMillis()): Float {
        trim(now)
        return ticks.size * 1_000f / windowMs
    }

    @Synchronized
    fun reset() = ticks.clear()

    private fun trim(now: Long) {
        while (ticks.isNotEmpty() && now - ticks.first() > windowMs) ticks.removeFirst()
    }
}
