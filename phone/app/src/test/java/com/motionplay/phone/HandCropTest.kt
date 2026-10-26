package com.motionplay.phone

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
}
