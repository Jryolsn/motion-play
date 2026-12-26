package com.motionplay.phone

import java.util.concurrent.Executors
import java.util.concurrent.ScheduledExecutorService
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference

/**
 * Decouples the send rate from the camera and inference rate: [offer] can be called at any
 * rate, and the newest unsent value is passed to [sink] on a fixed clock of [rateHz].
 */
class FixedRateSampler<T : Any>(
    private val rateHz: Int,
    private val sink: (T) -> Unit,
) {
    private val latest = AtomicReference<T?>(null)
    private var scheduler: ScheduledExecutorService? = null

    fun offer(value: T) = latest.set(value)

    fun start() {
        if (scheduler != null) return
        val periodMicros = 1_000_000L / rateHz
        scheduler = Executors.newSingleThreadScheduledExecutor().also {
            it.scheduleAtFixedRate({ latest.getAndSet(null)?.let(sink) }, 0, periodMicros, TimeUnit.MICROSECONDS)
        }
    }

    fun stop() {
        scheduler?.shutdownNow()
        scheduler = null
        // Don't send a stale pose when started again.
        latest.set(null)
    }
}
