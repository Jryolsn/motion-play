package com.motionplay.phone

import android.content.Context
import android.net.wifi.WifiManager
import android.util.Log
import java.net.DatagramPacket
import java.net.DatagramSocket
import java.net.InetAddress
import java.net.InetSocketAddress
import java.net.SocketAddress
import java.net.SocketTimeoutException
import java.nio.ByteBuffer
import java.nio.ByteOrder

/**
 * Finds the TV app by listening for the beacon it broadcasts on the local network
 * (see docs/pose-protocol.md). [onBeacon] runs on a background thread for every valid beacon,
 * which also tells that the TV app is still running. Call [start] and [stop] from one thread;
 * it can be started again after a stop.
 */
class TvDiscovery(context: Context, private val onBeacon: (InetAddress, Int) -> Unit) {
    private val multicastLock = (context.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager)
        .createMulticastLock("motion-play").apply { setReferenceCounted(false) }

    /** One start/stop cycle, so an old thread can never see the next run's flag. */
    private class Run {
        @Volatile var running = true
        @Volatile var socket: DatagramSocket? = null
    }

    private var run: Run? = null

    fun start() {
        if (run != null) return
        val current = Run().also { run = it }
        // Many phones drop broadcast packets unless a multicast lock is held.
        multicastLock.acquire()
        Thread({ loop(current) }, "TvDiscovery").start()
    }

    fun stop() {
        val current = run ?: return
        run = null
        current.running = false
        // Closing makes a blocked receive() throw at once.
        current.socket?.close()
        if (multicastLock.isHeld) multicastLock.release()
    }

    private fun loop(run: Run) {
        while (run.running) {
            try {
                listen(run)
            } catch (e: Exception) {
                if (!run.running) break
                // For example port 5006 taken by another app: try again until it is free.
                Log.w(TAG, "Discovery failed, retrying", e)
                Thread.sleep(RETRY_MS)
            }
        }
    }

    private fun listen(run: Run) {
        val buffer = ByteArray(64)
        DatagramSocket(null as SocketAddress?).use { socket ->
            run.socket = socket
            if (!run.running) return
            socket.reuseAddress = true
            socket.broadcast = true
            socket.soTimeout = 1000
            socket.bind(InetSocketAddress(BEACON_PORT))
            while (run.running) {
                val packet = DatagramPacket(buffer, buffer.size)
                try {
                    socket.receive(packet)
                } catch (e: SocketTimeoutException) {
                    continue
                }
                val port = parseBeacon(packet) ?: continue
                if (port == 0) continue
                if (run.running) onBeacon(packet.address, port)
            }
        }
    }

    private fun parseBeacon(packet: DatagramPacket): Int? {
        if (packet.length < BEACON_SIZE) return null
        val bytes = ByteBuffer.wrap(packet.data, 0, packet.length).order(ByteOrder.LITTLE_ENDIAN)
        if (bytes.int != BEACON_MAGIC || bytes.get().toInt() != BEACON_VERSION) return null
        return bytes.short.toInt() and 0xFFFF
    }

    companion object {
        private const val TAG = "TvDiscovery"
        const val BEACON_PORT = 5006
        private const val BEACON_MAGIC = 0x5654504D // "MPTV" little-endian
        private const val BEACON_VERSION = 1
        private const val BEACON_SIZE = 7
        private const val RETRY_MS = 2_000L
    }
}
