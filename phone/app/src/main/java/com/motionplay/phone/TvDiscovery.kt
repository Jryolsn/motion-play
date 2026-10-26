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
 * (see docs/pose-protocol.md). [onFound] runs on a background thread whenever the TV's
 * address or port changes.
 */
class TvDiscovery(context: Context, private val onFound: (InetAddress, Int) -> Unit) {
    private val multicastLock = (context.applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager)
        .createMulticastLock("motion-play").apply { setReferenceCounted(false) }

    @Volatile private var running = false
    private var thread: Thread? = null

    fun start() {
        if (running) return
        running = true
        // Many phones drop broadcast packets unless a multicast lock is held.
        multicastLock.acquire()
        thread = Thread({
            try {
                listen()
            } catch (e: Exception) {
                if (running) Log.w(TAG, "Discovery stopped", e)
            }
        }, "TvDiscovery").also { it.start() }
    }

    fun stop() {
        running = false
        thread?.interrupt()
        thread = null
        if (multicastLock.isHeld) multicastLock.release()
    }

    private fun listen() {
        var last: Pair<InetAddress, Int>? = null
        val buffer = ByteArray(64)
        DatagramSocket(null as SocketAddress?).use { socket ->
            socket.reuseAddress = true
            socket.broadcast = true
            socket.soTimeout = 1000
            socket.bind(InetSocketAddress(BEACON_PORT))
            while (running) {
                val packet = DatagramPacket(buffer, buffer.size)
                try {
                    socket.receive(packet)
                } catch (e: SocketTimeoutException) {
                    continue
                }
                val port = parseBeacon(packet) ?: continue
                val found = packet.address to port
                if (found != last) {
                    last = found
                    onFound(packet.address, port)
                }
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
    }
}
