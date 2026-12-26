package com.motionplay.phone

/**
 * Decides how often hand tracking runs, so the pose keeps its frame rate and the phone does
 * not overheat. Hands run on every [interval]th camera frame; 0 pauses them.
 *
 * Not thread-safe: call [update] and [shouldRun] from one thread, or read [interval] only.
 */
class HandThrottle {
    enum class Heat { NORMAL, WARM, HOT }

    @Volatile var interval = 1
        private set
    var heat = Heat.NORMAL
        set(value) {
            field = value
            interval = currentInterval()
        }

    private var loadInterval = 1
    private var slowSince = NOT_SET
    private var fastSince = NOT_SET

    /** Call about twice a second with the camera and pose frame rates. */
    fun update(cameraFps: Float, poseFps: Float, nowMs: Long) {
        // Only the pose falling behind the camera counts, not a camera that is slow itself.
        val slow = cameraFps >= MIN_CAMERA_FPS && poseFps < cameraFps * SLOW_RATIO
        val fast = poseFps >= cameraFps * FAST_RATIO
        slowSince = if (!slow) NOT_SET else if (slowSince == NOT_SET) nowMs else slowSince
        fastSince = if (!fast) NOT_SET else if (fastSince == NOT_SET) nowMs else fastSince
        if (slowSince != NOT_SET && nowMs - slowSince >= SLOW_FOR_MS && loadInterval < MAX_INTERVAL) {
            loadInterval++
            slowSince = nowMs
        }
        if (fastSince != NOT_SET && nowMs - fastSince >= FAST_FOR_MS && loadInterval > 1) {
            loadInterval--
            fastSince = nowMs
        }
        interval = currentInterval()
    }

    fun shouldRun(frame: Long): Boolean {
        val n = interval
        return n > 0 && frame % n == 0L
    }

    private fun currentInterval(): Int = when (heat) {
        Heat.HOT -> 0
        Heat.WARM -> maxOf(loadInterval, 2)
        Heat.NORMAL -> loadInterval
    }

    companion object {
        const val MAX_INTERVAL = 3
        private const val MIN_CAMERA_FPS = 10f
        private const val SLOW_RATIO = 0.85f
        private const val FAST_RATIO = 0.95f
        private const val SLOW_FOR_MS = 3_000L
        private const val FAST_FOR_MS = 60_000L
        private const val NOT_SET = -1L

        private const val MIN_HAND_AGE_MS = 200L
        private const val MAX_HAND_AGE_MS = 500L

        /**
         * How old a hand result may be and still go out with a pose packet. Hands run on every
         * [interval]th frame, so at a low camera rate a fixed limit would make them blink.
         */
        fun maxHandAgeMs(interval: Int, cameraFps: Float): Long {
            if (interval <= 0 || cameraFps <= 0f) return MIN_HAND_AGE_MS
            val age = ((interval + 1) * 1000f / cameraFps).toLong() + 100
            return age.coerceIn(MIN_HAND_AGE_MS, MAX_HAND_AGE_MS)
        }

        /** Maps PowerManager.THERMAL_STATUS_* (API 29+) to a heat level. */
        fun heatFor(thermalStatus: Int): Heat = when {
            thermalStatus >= 3 -> Heat.HOT // SEVERE and above
            thermalStatus == 2 -> Heat.WARM // MODERATE
            else -> Heat.NORMAL
        }
    }
}
