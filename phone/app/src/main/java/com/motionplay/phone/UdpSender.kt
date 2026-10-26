package com.motionplay.phone

import android.util.Log
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarkerResult
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.nio.ByteBuffer
import java.nio.ByteOrder

/** Sends pose packets over UDP in the format of docs/pose-protocol.md. Not thread-safe. */
class UdpSender(val address: InetAddress, val port: Int) {
    private val socket = DatagramSocket()
    private val buffer = ByteBuffer.allocate(PACKET_SIZE).order(ByteOrder.LITTLE_ENDIAN)
    private var sequence = 0

    fun send(result: PoseLandmarkerResult) {
        val world = result.worldLandmarks().firstOrNull() ?: return
        // Visibility is only reliably filled in on the normalized landmarks.
        val image = result.landmarks().firstOrNull() ?: return
        if (world.size != LANDMARK_COUNT || image.size != LANDMARK_COUNT) return

        buffer.clear()
        buffer.putInt(MAGIC)
        buffer.put(VERSION.toByte())
        buffer.put(0)
        buffer.putShort(LANDMARK_COUNT.toShort())
        buffer.putInt(sequence++)
        buffer.putInt(System.currentTimeMillis().toInt())
        for (i in 0 until LANDMARK_COUNT) {
            buffer.putFloat(world[i].x())
            buffer.putFloat(world[i].y())
            buffer.putFloat(world[i].z())
            buffer.putFloat(image[i].visibility().orElse(1f))
        }
        try {
            socket.send(DatagramPacket(buffer.array(), buffer.position(), address, port))
        } catch (e: Exception) {
            Log.w(TAG, "Send failed", e)
        }
    }

    fun close() = socket.close()

    companion object {
        private const val TAG = "UdpSender"
        private const val MAGIC = 0x534F504D // "MPOS" little-endian
        private const val VERSION = 1
        const val LANDMARK_COUNT = 33
        private const val PACKET_SIZE = 16 + LANDMARK_COUNT * 16
    }
}
