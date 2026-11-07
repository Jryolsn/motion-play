package com.motionplay.phone

import kotlin.math.atan2
import kotlin.math.hypot

/**
 * Checks how the phone is placed: whether the whole body is in the frame at a good distance,
 * and whether the phone stands upright. Same rules as the TV's FrameGuide.
 */
object PlacementCheck {

    enum class Framing { OK, NO_PLAYER, MOVE_BACK, SHOW_FEET, SHOW_HEAD, MOVE_CLOSER, STEP_LEFT, STEP_RIGHT }

    enum class Tilt { OK, CAMERA_POINTS_UP, CAMERA_POINTS_DOWN, FLAT }

    /** A landmark in the upright, unmirrored frame: x and y as a share of width and height. */
    data class Point(val x: Float, val y: Float, val visibility: Float)

    private const val MIN_VISIBILITY = 0.5f
    private val HEAD = 0..8
    private val TORSO = listOf(11, 12, 23, 24)
    private val FEET = 27..32
    private const val EDGE_MARGIN = 0.02f
    private const val MAX_BODY_HEIGHT = 0.92f
    private const val MIN_BODY_HEIGHT = 0.25f
    private const val MAX_CENTER_OFFSET = 0.25f
    /** Lean that still counts as upright, in degrees. */
    const val MAX_TILT = 12.0
    /** Beyond this the phone lies down rather than leans. */
    private const val FLAT_TILT = 60.0

    fun framing(points: List<Point>): Framing {
        if (points.size < 33 || TORSO.any { points[it].visibility < MIN_VISIBILITY }) return Framing.NO_PLAYER
        val top = HEAD.map { points[it] }.filter { it.visibility >= MIN_VISIBILITY }.minOfOrNull { it.y }
        val bottom = FEET.map { points[it] }.filter { it.visibility >= MIN_VISIBILITY }.maxOfOrNull { it.y }
        val headOk = top != null && top > EDGE_MARGIN
        val feetOk = bottom != null && bottom < 1f - EDGE_MARGIN
        return when {
            !headOk && !feetOk -> Framing.MOVE_BACK
            !feetOk -> Framing.SHOW_FEET
            !headOk -> Framing.SHOW_HEAD
            bottom!! - top!! > MAX_BODY_HEIGHT -> Framing.MOVE_BACK
            bottom - top < MIN_BODY_HEIGHT -> Framing.MOVE_CLOSER
            else -> {
                // The camera faces the player, so the left of the image is the player's right.
                val center = (points[23].x + points[24].x) / 2f
                when {
                    center < 0.5f - MAX_CENTER_OFFSET -> Framing.STEP_LEFT
                    center > 0.5f + MAX_CENTER_OFFSET -> Framing.STEP_RIGHT
                    else -> Framing.OK
                }
            }
        }
    }

    /**
     * How far the camera points up (positive) or down from level, in degrees, from the gravity
     * sensor (device axes, m/s²). Works in portrait and landscape.
     */
    fun cameraPitch(gx: Float, gy: Float, gz: Float, frontCamera: Boolean): Double {
        // Gravity along +z means the screen faces up, so the front camera points up.
        val screenUp = Math.toDegrees(atan2(gz.toDouble(), hypot(gx.toDouble(), gy.toDouble())))
        return if (frontCamera) screenUp else -screenUp
    }

    fun tilt(pitch: Double): Tilt = when {
        kotlin.math.abs(pitch) > FLAT_TILT -> Tilt.FLAT
        pitch > MAX_TILT -> Tilt.CAMERA_POINTS_UP
        pitch < -MAX_TILT -> Tilt.CAMERA_POINTS_DOWN
        else -> Tilt.OK
    }
}
