package com.motionplay.phone

/**
 * The error text for the stats box. Camera and pose errors are kept apart so that recovering
 * from one does not hide the other, and so that each clears when its own part works again.
 */
class ErrorState {
    @Volatile var camera: String? = null
    @Volatile var pose: String? = null

    val message: String? get() = camera ?: pose
}
