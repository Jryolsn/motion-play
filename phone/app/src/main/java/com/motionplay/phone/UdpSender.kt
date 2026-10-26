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

    fun send(result: PoseLandmarkerResult, imageWidth: Int, imageHeight: Int) {
        val world = result.worldLandmarks().firstOrNull() ?: return
        // Visibility is only reliably filled in on the normalized landmarks.
        val image = result.landmarks().firstOrNull() ?: return
        if (world.size != LANDMARK_COUNT || image.size != LANDMARK_COUNT) return

        buffer.clear()
        buffer.putInt(MAGIC)
        buffer.put(VERSION.toByte())
        buffer.put(FLAG_IMAGE_LANDMARKS.toByte())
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
        private const val FLAG_IMAGE_LANDMARKS = 1
        const val LANDMARK_COUNT = 33
        private const val PACKET_SIZE = 16 + LANDMARK_COUNT * 16 + 4 + LANDMARK_COUNT * 8
    }
}

/** A pose result with the size of the upright frame it was detected in. */
class PoseFrame(val result: PoseLandmarkerResult, val imageWidth: Int, val imageHeight: Int)
