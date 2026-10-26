package com.motionplay.phone

import com.motionplay.phone.PlacementCheck.Framing
import com.motionplay.phone.PlacementCheck.Point
import com.motionplay.phone.PlacementCheck.Tilt
import org.junit.Assert.assertEquals
import org.junit.Test

class PlacementCheckTest {

    /** A person 0.6 of the frame tall, centered: head at 0.2, feet at 0.8. */
    private fun standing(scale: Float = 1f, dx: Float = 0f, dy: Float = 0f): List<Point> {
        val points = MutableList(33) { Point(0.5f, 0.5f, 1f) }
        fun put(i: Int, x: Float, y: Float) {
            points[i] = Point(0.5f + (x - 0.5f) * scale + dx, 0.5f + (y - 0.5f) * scale + dy, 1f)
        }
        for (i in 0..8) put(i, 0.5f, 0.2f)
        put(11, 0.55f, 0.3f); put(12, 0.45f, 0.3f)
        for (i in 13..22) put(i, 0.5f, 0.45f)
        put(23, 0.53f, 0.5f); put(24, 0.47f, 0.5f)
        put(25, 0.53f, 0.65f); put(26, 0.47f, 0.65f)
        for (i in 27..32) put(i, 0.5f, 0.8f)
        return points
    }

    @Test fun centeredPersonFits() = assertEquals(Framing.OK, PlacementCheck.framing(standing()))

    @Test fun feetBelowFrame() = assertEquals(Framing.SHOW_FEET, PlacementCheck.framing(standing(dy = 0.3f)))

    @Test fun headAboveFrame() = assertEquals(Framing.SHOW_HEAD, PlacementCheck.framing(standing(dy = -0.3f)))

    @Test fun tooClose() = assertEquals(Framing.MOVE_BACK, PlacementCheck.framing(standing(scale = 2f)))

    @Test fun tooFar() = assertEquals(Framing.MOVE_CLOSER, PlacementCheck.framing(standing(scale = 0.5f)))

    @Test fun offCenter() {
        assertEquals(Framing.STEP_LEFT, PlacementCheck.framing(standing(dx = -0.4f)))
        assertEquals(Framing.STEP_RIGHT, PlacementCheck.framing(standing(dx = 0.4f)))
    }

    @Test fun hiddenTorsoIsNoPlayer() {
        val points = standing().toMutableList()
        points[23] = points[23].copy(visibility = 0f)
        assertEquals(Framing.NO_PLAYER, PlacementCheck.framing(points))
        assertEquals(Framing.NO_PLAYER, PlacementCheck.framing(emptyList()))
    }

    @Test fun pitchFromGravity() {
        assertEquals(0.0, PlacementCheck.cameraPitch(0f, 9.81f, 0f, frontCamera = true), 0.01)
        assertEquals(0.0, PlacementCheck.cameraPitch(9.81f, 0f, 0f, frontCamera = true), 0.01)
        assertEquals(45.0, PlacementCheck.cameraPitch(0f, 1f, 1f, frontCamera = true), 0.01)
        assertEquals(-45.0, PlacementCheck.cameraPitch(0f, 1f, 1f, frontCamera = false), 0.01)
    }

    @Test fun tiltLimits() {
        assertEquals(Tilt.OK, PlacementCheck.tilt(5.0))
        assertEquals(Tilt.CAMERA_POINTS_UP, PlacementCheck.tilt(20.0))
        assertEquals(Tilt.CAMERA_POINTS_DOWN, PlacementCheck.tilt(-20.0))
        assertEquals(Tilt.FLAT, PlacementCheck.tilt(80.0))
    }
}
