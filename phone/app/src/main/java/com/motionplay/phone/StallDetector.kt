package com.motionplay.phone

/**
 * True when frames go in but no results come out for [timeoutMs]. MediaPipe does not report
 * graph errors at runtime, so this is how a dead landmarker is noticed. A gap in the frames
 * (camera paused, no hands to crop) restarts the wait, since dropped frames are never answered.
 */
class StallDetector(private val timeoutMs: Long = 3_000) {
    private var firstUnanswered = 0L
    private var lastSubmitted = 0L

    @Synchronized fun submitted(now: Long) {
        if (firstUnanswered == 0L || now - lastSubmitted > timeoutMs) firstUnanswered = now
        lastSubmitted = now
    }

    @Synchronized fun answered() {
        firstUnanswered = 0L
    }

    @Synchronized fun stalled(now: Long) =
        firstUnanswered != 0L && now - lastSubmitted <= timeoutMs && now - firstUnanswered > timeoutMs

    @Synchronized fun reset() {
        firstUnanswered = 0L
        lastSubmitted = 0L
    }
}
