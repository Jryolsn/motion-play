package com.motionplay.phone

/**
 * Picks which TV to stream to when beacons come from several. Sticky: the current TV is kept
 * while it has been heard (or chosen) within [silenceMs], and a TV the user picked is kept
 * until [clearManual]. Main thread only.
 */
class TvSelector<T : Any>(private val silenceMs: Long = TV_BEACON_TIMEOUT_MS) {
    var current: T? = null
        private set
    var manual = false
        private set
    private var chosenAt = 0L
    private val lastHeard = HashMap<T, Long>()

    /** Records a beacon from [tv]. Returns the new target if the choice changed, else null. */
    fun heard(tv: T, now: Long): T? {
        lastHeard[tv] = now
        val cur = current
        if (cur == tv || manual) return null
        if (cur != null) {
            val lastSign = maxOf(lastHeard[cur] ?: Long.MIN_VALUE, chosenAt)
            if (now - lastSign < silenceMs) return null
        }
        current = tv
        manual = false
        chosenAt = now
        return tv
    }

    /** Sets the target, for a saved address at start or one the user picked. */
    fun choose(tv: T, manual: Boolean, now: Long) {
        current = tv
        this.manual = manual
        chosenAt = now
    }

    fun clearManual() {
        manual = false
    }

    fun lastHeard(tv: T): Long? = lastHeard[tv]

    /** The TVs heard within [silenceMs], newest first. */
    fun recent(now: Long): List<T> =
        lastHeard.entries.filter { now - it.value < silenceMs }.sortedByDescending { it.value }.map { it.key }
}
