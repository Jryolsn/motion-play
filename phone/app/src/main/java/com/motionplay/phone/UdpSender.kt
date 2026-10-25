package com.motionplay.phone

import android.util.Log
import com.google.mediapipe.tasks.components.containers.Landmark
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarkerResult
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.nio.ByteBuffer
import java.nio.ByteOrder
import java.util.concurrent.atomic.AtomicLong

/**
 * Sends pose packets over UDP per docs/pose-protocol.md.
 * Packet format (little-endian):
 *   0: 4 bytes  magic "MPOS"
 *   4: 1 byte   version (1)
 *   5: 1 byte   flags (0)
 *   6: 2 bytes  landmark count (u16, 33)
 *   8: 4 bytes  sequence number (u32)
 *   12: 4 bytes timestamp ms (u32, phone clock)
 *   16: 16*n    landmarks: x, y, z, visibility as float32 (MediaPipe world landmarks)
 */
class UdpSender(
    private val targetAddress: InetAddress,
    private val targetPort: Int,
) {
    private val socket = DatagramSocket()
    private val sequence = AtomicLong(0)
    private val buffer = ByteBuffer.allocate(544).order(ByteOrder.LITTLE_ENDIAN) // 33 landmarks = 544 bytes

    companion object {
        private const val TAG = "UdpSender"
        const val MAGIC = 0x534F504D // "MPOS" little-endian
        const val VERSION = 1
        const val LANDMARK_COUNT = 33
        const val HEADER_SIZE = 16
        const val LANDMARK_SIZE = 16
        const val PACKET_SIZE = HEADER_SIZE + LANDMARK_COUNT * LANDMARK_SIZE
    }

    fun send(result: PoseLandmarkerResult) {
        val worldLandmarks = result.worldLandmarks()
        if (worldLandmarks.isEmpty() || worldLandmarks[0].size != LANDMARK_COUNT) return

        buffer.rewind()
        buffer.putInt(MAGIC)
        buffer.put(VERSION.toByte())
        buffer.put(0) // flags
        buffer.putShort(LANDMARK_COUNT.toShort())
        val seq = sequence.getAndIncrement()
        buffer.putInt(seq.toInt())
        val ts = System.currentTimeMillis()
        buffer.putInt(ts.toInt())

        val landmarks = worldLandmarks[0]
        for (i in 0 until LANDMARK_COUNT) {
            val lm = landmarks[i]
            buffer.putFloat(lm.x())
            buffer.putFloat(lm.y())
            buffer.putFloat(lm.z())
            buffer.putFloat(lm.visibility().orElse(0f))
        }

        val packet = DatagramPacket(buffer.array(), buffer.position(), targetAddress, targetPort)
        try {
            socket.send(packet)
        } catch (e: Exception) {
            Log.e(TAG, "Send failed", e)
        }
    }

    fun close() {
        socket.close()
    }
}