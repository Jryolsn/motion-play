package com.motionplay.phone

import org.junit.Assert.assertArrayEquals
import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test
import java.io.File
import java.nio.ByteBuffer

/** Compares the encoder with the golden packets in docs/fixtures (see make_fixtures.py). */
class PosePacketEncoderTest {
    private val fixtures = File(System.getProperty("fixtures.dir") ?: "../../docs/fixtures")

    private fun fixture(name: String) = File(fixtures, name).readBytes()

    // Same values as make_fixtures.py.
    private fun pose(left: Boolean, right: Boolean, hasHands: Boolean): PoseData {
        val n = PosePacketEncoder.LANDMARK_COUNT
        val world = FloatArray(n * 3)
        val visibility = FloatArray(n)
        val image = FloatArray(n * 2)
        for (i in 0 until n) {
            world[i * 3] = i + 0.25f
            world[i * 3 + 1] = -(i + 0.5f)
            world[i * 3 + 2] = i + 0.75f
            visibility[i] = i / 64f
            image[i * 2] = i / 32f
            image[i * 2 + 1] = 1f - i / 64f
        }
        fun hand(base: Int) = FloatArray(PosePacketEncoder.HAND_LANDMARKS * 3) { base + it * 0.5f }
        return PoseData(
            world, visibility, image, 0.5625f,
            if (left) hand(100) else null, if (right) hand(200) else null, hasHands,
        )
    }

    private fun encode(pose: PoseData): ByteArray {
        val buffer = ByteBuffer.allocate(PosePacketEncoder.MAX_SIZE)
        PosePacketEncoder.encode(pose, 0x01020304, 123456789, buffer)
        return buffer.array().copyOf(buffer.position())
    }

    @Test
    fun poseWithHandsMatchesFixture() {
        assertArrayEquals(fixture("pose_with_hands.bin"), encode(pose(left = true, right = true, hasHands = true)))
    }

    @Test
    fun missingHandMatchesFixture() {
        assertArrayEquals(fixture("pose_left_hand_only.bin"), encode(pose(left = true, right = false, hasHands = true)))
    }

    @Test
    fun poseWithoutHandsMatchesFixture() {
        assertArrayEquals(fixture("pose_without_hands.bin"), encode(pose(left = false, right = false, hasHands = false)))
    }

    @Test
    fun packetSizes() {
        assertEquals(1324, PosePacketEncoder.MAX_SIZE)
        assertEquals(812, encode(pose(left = false, right = false, hasHands = false)).size)
    }

    @Test
    fun beaconFixtureParses() {
        val bytes = fixture("beacon.bin")
        assertEquals(5005, TvBeacon.parse(bytes, bytes.size))
    }

    @Test
    fun badBeaconsAreIgnored() {
        val good = fixture("beacon.bin")
        assertNull(TvBeacon.parse(good, TvBeacon.SIZE - 1))
        assertNull(TvBeacon.parse(good, good.size + 1))
        assertNull(TvBeacon.parse(good.copyOf().also { it[0] = 0 }, good.size))
        assertNull(TvBeacon.parse(good.copyOf().also { it[4] = 2 }, good.size))
    }
}
