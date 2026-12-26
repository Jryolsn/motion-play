package com.motionplay.phone

import android.util.Log
import com.google.mediapipe.tasks.vision.poselandmarker.PoseLandmarkerResult
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.nio.ByteBuffer

/** Sends pose packets over UDP in the format of docs/pose-protocol.md. Not thread-safe. */
class UdpSender(val address: InetAddress, val port: Int) {
    private val socket = DatagramSocket()
    private val buffer = ByteBuffer.allocate(PosePacketEncoder.MAX_SIZE)
    private var sequence = 0

    fun send(pose: PoseData) {
        PosePacketEncoder.encode(pose, sequence++, System.currentTimeMillis().toInt(), buffer)
        try {
            socket.send(DatagramPacket(buffer.array(), buffer.position(), address, port))
        } catch (e: Exception) {
            Log.w(TAG, "Send failed", e)
        }
    }

    fun close() = socket.close()

    companion object {
        private const val TAG = "UdpSender"
    }
}

/**
 * Copies a MediaPipe result into [PoseData], so the sampler holds no MediaPipe objects. Null
 * if the result has no complete pose.
 */
fun poseData(result: PoseLandmarkerResult, imageWidth: Int, imageHeight: Int, hands: HandTracker.Hands?): PoseData? {
    val world = result.worldLandmarks().firstOrNull() ?: return null
    // Visibility is only reliably filled in on the normalized landmarks.
    val image = result.landmarks().firstOrNull() ?: return null
    val n = PosePacketEncoder.LANDMARK_COUNT
    if (world.size != n || image.size != n) return null
    val worldXyz = FloatArray(n * 3)
    val visibility = FloatArray(n)
    val imageXy = FloatArray(n * 2)
    for (i in 0 until n) {
        worldXyz[i * 3] = world[i].x()
        worldXyz[i * 3 + 1] = world[i].y()
        worldXyz[i * 3 + 2] = world[i].z()
        visibility[i] = image[i].visibility().orElse(1f)
        imageXy[i * 2] = image[i].x()
        imageXy[i * 2 + 1] = image[i].y()
    }
    // Where the body is in the frame, so the TV can move the avatar around the room.
    val aspect = imageWidth.toFloat() / imageHeight
    return PoseData(worldXyz, visibility, imageXy, aspect, hands?.left, hands?.right, hands != null)
}
