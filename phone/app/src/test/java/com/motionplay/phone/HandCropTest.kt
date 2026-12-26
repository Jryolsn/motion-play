package com.motionplay.phone

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Test

class HandCropTest {
    @Test
    fun tilePointsMapBackToTheFrame() {
        // A crop 0.2 frame heights wide, centered in a 3:4 portrait frame.
        val crop = HandTracker.Crop(0.5f, 0.5f, 0.2f, 0.75f)
        val (cx, cy) = crop.toFrame(0.5f, 0.5f)
        assertEquals(0.5f, cx, 1e-6f)
        assertEquals(0.5f, cy, 1e-6f)
        // The tile's right edge is 0.1 frame heights = 0.1333 frame widths from the center.
        val (rx, by) = crop.toFrame(1f, 1f)
        assertEquals(0.5f + 0.1f / 0.75f, rx, 1e-6f)
        assertEquals(0.6f, by, 1e-6f)
    }

    @Test
    fun toTileUndoesToFrame() {
        val crop = HandTracker.Crop(0.3f, 0.6f, 0.25f, 0.75f)
        val (x, y) = crop.toFrame(0.2f, 0.7f)
        val (u, v) = crop.toTile(x, y)
        assertEquals(0.2f, u, 1e-5f)
        assertEquals(0.7f, v, 1e-5f)
    }

    private fun cropWithWrist(u: Float, v: Float) = HandTracker.Crop(0.5f, 0.5f, 0.2f, 0.75f, u, v)

    @Test
    fun handsCloseTogetherGoToTheNearestWrist() {
        val crops = listOf(cropWithWrist(0.5f, 0.5f), cropWithWrist(0.5f, 0.5f))
        // Each tile shows both hands. In the combined image tile 0 is x 0..0.5, tile 1 is 0.5..1.
        // Listed in the model's order, which says nothing about whose hand it is.
        val wrists = listOf(0.4f to 0.5f, 0.75f to 0.5f, 0.25f to 0.52f, 0.6f to 0.5f)
        assertArrayEquals(intArrayOf(2, 1), HandTracker.pickHands(wrists, crops))
    }

    @Test
    fun aHandFarFromThePoseWristIsRejected() {
        val crops = listOf(cropWithWrist(0.3f, 0.3f), null)
        // Tile point (0.9, 0.9) is 0.85 tile widths from the wrist.
        assertArrayEquals(intArrayOf(-1, -1), HandTracker.pickHands(listOf(0.45f to 0.9f), crops))
    }

    @Test
    fun oneHandIsNotUsedForBothSides() {
        val crops = listOf(cropWithWrist(0.9f, 0.5f), cropWithWrist(0.1f, 0.5f))
        // Right on the tile border, near both wrists; the closer one (tile 1) gets it.
        assertArrayEquals(intArrayOf(-1, 0), HandTracker.pickHands(listOf(0.53f to 0.5f), crops))
    }
}
