package com.motionplay.phone

import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * One pose ready to send, without Android or MediaPipe types. Arrays are flat: [world] is
 * x, y, z per landmark in MediaPipe world axes, [image] is normalized x, y per landmark.
 * Hands are 21 x, y, z each, null if not found; [hasHands] says whether hands were tracked.
 */
class PoseData(
    val world: FloatArray,
    val visibility: FloatArray,
    val image: FloatArray,
    val aspect: Float,
    val leftHand: FloatArray?,
    val rightHand: FloatArray?,
    val hasHands: Boolean,
)

/** Writes [PoseData] as a pose packet (docs/pose-protocol.md). Golden files: docs/fixtures. */
object PosePacketEncoder {
    const val LANDMARK_COUNT = 33
    const val HAND_LANDMARKS = 21
    const val MAGIC = 0x534F504D // "MPOS" little-endian
    const val VERSION = 1
    const val FLAG_IMAGE_LANDMARKS = 1
    const val FLAG_HANDS = 2
    const val MAX_SIZE = 16 + LANDMARK_COUNT * 16 + 4 + LANDMARK_COUNT * 8 + 2 * (4 + HAND_LANDMARKS * 12)

    /** Clears [out] and writes the packet from its start; [out] must hold [MAX_SIZE] bytes. */
    fun encode(pose: PoseData, sequence: Int, timestampMs: Int, out: ByteBuffer) {
        out.clear()
        out.order(ByteOrder.LITTLE_ENDIAN)
        out.putInt(MAGIC)
        out.put(VERSION.toByte())
        val flags = if (pose.hasHands) FLAG_IMAGE_LANDMARKS or FLAG_HANDS else FLAG_IMAGE_LANDMARKS
        out.put(flags.toByte())
        out.putShort(LANDMARK_COUNT.toShort())
        out.putInt(sequence)
        out.putInt(timestampMs)
        for (i in 0 until LANDMARK_COUNT) {
            out.putFloat(pose.world[i * 3])
            out.putFloat(pose.world[i * 3 + 1])
            out.putFloat(pose.world[i * 3 + 2])
            out.putFloat(pose.visibility[i])
        }
        out.putFloat(pose.aspect)
        for (i in 0 until LANDMARK_COUNT * 2) out.putFloat(pose.image[i])
        if (pose.hasHands) {
            // The person's left hand first.
            for (hand in listOf(pose.leftHand, pose.rightHand)) {
                out.putFloat(if (hand != null) 1f else 0f)
                for (j in 0 until HAND_LANDMARKS * 3) out.putFloat(hand?.get(j) ?: 0f)
            }
        }
    }
}

/** The TV's discovery beacon (docs/pose-protocol.md). */
object TvBeacon {
    const val SIZE = 7
    private const val MAGIC = 0x5654504D // "MPTV" little-endian
    private const val VERSION = 1

    /** The pose port the beacon announces, or null if the bytes are not a beacon. */
    fun parse(bytes: ByteArray, length: Int): Int? {
        if (length < SIZE || length > bytes.size) return null
        val buffer = ByteBuffer.wrap(bytes, 0, length).order(ByteOrder.LITTLE_ENDIAN)
        if (buffer.int != MAGIC || buffer.get().toInt() != VERSION) return null
        return buffer.short.toInt() and 0xFFFF
    }
}
