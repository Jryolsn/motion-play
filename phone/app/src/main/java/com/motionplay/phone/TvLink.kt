package com.motionplay.phone

/** Whether the phone has a TV to play on. */
enum class TvLink { SEARCHING, WAITING, CONNECTED }

/**
 * The TV's beacon (every second) is the proof that its app runs. A typed address counts as
 * connected without beacons, since broadcasts may be blocked on that network.
 */
fun tvLink(hasSender: Boolean, manual: Boolean, msSinceBeacon: Long?): TvLink = when {
    !hasSender -> TvLink.SEARCHING
    msSinceBeacon != null && msSinceBeacon < TV_BEACON_TIMEOUT_MS -> TvLink.CONNECTED
    manual -> TvLink.CONNECTED
    else -> TvLink.WAITING
}

const val TV_BEACON_TIMEOUT_MS = 5_000L
