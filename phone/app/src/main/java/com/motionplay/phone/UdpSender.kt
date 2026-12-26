package com.motionplay.phone

import android.net.Network
import android.util.Log
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarkerResult
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Sends pose packets over UDP in the format of docs/pose-protocol.md. Not thread-safe.
 * The socket is bound to [network] (the Wi-Fi) when given, else it follows the default network.
 */
class UdpSender(val address: InetAddress, val port: Int, val network: Network?) {
    private val socket = DatagramSocket().also { s ->
        // Unbound still works when the phone is the hotspot or on Ethernet.
        network?.let { n -> runCatching { n.bindSocket(s) }.onFailure { Log.w(TAG, "Could not bind to Wi-Fi", it) } }
    }
    private val buffer = ByteBuffer.allocate(PACKET_SIZE).order(ByteOrder.LITTLE_ENDIAN)
    private var sequence = 0

    /** True while sends fail, for example with Wi-Fi off. */
    @Volatile var failing = false
        private set

    /** Returns true if the packet was sent. */
    fun send(result: PoseLandmarkerResult, imageWidth: Int, imageHeight: Int, hands: HandTracker.Hands?): Boolean {
        val world = result.worldLandmarks().firstOrNull() ?: return false
        // Visibility is only reliably filled in on the normalized landmarks.
        val image = result.landmarks().firstOrNull() ?: return false
        if (world.size != LANDMARK_COUNT || image.size != LANDMARK_COUNT) return false

        buffer.clear()
        buffer.putInt(MAGIC)
        buffer.put(VERSION.toByte())
        val flags = if (hands != null) FLAG_IMAGE_LANDMARKS or FLAG_HANDS else FLAG_IMAGE_LANDMARKS
        buffer.put(flags.toByte())
        buffer.putShort(LANDMARK_COUNT.toShort())
        buffer.putInt(sequence++)
        buffer.putInt(System.currentTimeMillis().toInt())
        for (i in 0 until LANDMARK_COUNT) {
            buffer.putFloat(world[i].x())
            buffer.putFloat(world[i].y())
            buffer.putFloat(world[i].z())
            buffer.putFloat(image[i].visibility().orElse(1f))
        }
        // Where the body is in the frame, so the TV can move the avatar around the room.
        buffer.putFloat(imageWidth.toFloat() / imageHeight)
        for (i in 0 until LANDMARK_COUNT) {
            buffer.putFloat(image[i].x())
            buffer.putFloat(image[i].y())
        }
        if (hands != null) {
            for (hand in listOf(hands.left, hands.right)) {
                buffer.putFloat(if (hand != null) 1f else 0f)
                for (j in 0 until HandTracker.HAND_LANDMARKS * 3) buffer.putFloat(hand?.get(j) ?: 0f)
            }
        }
        return try {
            socket.send(DatagramPacket(buffer.array(), buffer.position(), address, port))
            if (failing) Log.i(TAG, "Sending works again")
            failing = false
            true
        } catch (e: Exception) {
            // Once per failure period, not 30 stack traces a second.
            if (!failing) Log.w(TAG, "Send failed", e)
            failing = true
            false
        }
    }

    fun close() = socket.close()

    companion object {
        private const val TAG = "UdpSender"
        private const val MAGIC = 0x534F504D // "MPOS" little-endian
        private const val VERSION = 1
        private const val FLAG_IMAGE_LANDMARKS = 1
        private const val FLAG_HANDS = 2
        const val LANDMARK_COUNT = 33
        private const val PACKET_SIZE =
            16 + LANDMARK_COUNT * 16 + 4 + LANDMARK_COUNT * 8 + 2 * (4 + HandTracker.HAND_LANDMARKS * 12)
    }
}

/** A pose result with the size of the upright frame it was detected in, and the newest hands. */
class PoseFrame(
    val result: PoseLandmarkerResult,
    val imageWidth: Int,
    val imageHeight: Int,
    val hands: HandTracker.Hands?,
)
