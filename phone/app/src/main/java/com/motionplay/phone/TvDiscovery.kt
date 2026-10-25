package com.motionplay.phone

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.util.Log
import java.util.concurrent.CountDownLatch
import java.util.concurrent.TimeUnit
import java.util.concurrent.atomic.AtomicReference

/**
 * Discovers the TV app via mDNS (NSD). Looks for service type "_motion-play._udp.".
 * Returns the first resolved service's InetAddress and port.
 */
class TvDiscovery(private val context: Context) {
    private val nsdManager = context.getSystemService(Context.NSD_SERVICE) as NsdManager
    private val serviceType = "_motion-play._udp."
    private var discoveryListener: NsdManager.DiscoveryListener? = null
    private var resolveListener: ResolveListener? = null

    interface Callback {
        fun onFound(address: java.net.InetAddress, port: Int)
        fun onError(message: String)
    }

    fun start(callback: Callback) {
        stop()

        discoveryListener = object : NsdManager.DiscoveryListener {
            override fun onDiscoveryStarted(regType: String) {
                Log.d(TAG, "Discovery started: $regType")
            }

            override fun onServiceFound(serviceInfo: NsdServiceInfo) {
                Log.d(TAG, "Service found: ${serviceInfo.serviceName}")
                if (serviceInfo.serviceType == serviceType) {
                    resolveListener = ResolveListener(callback)
                    nsdManager.resolveService(serviceInfo, resolveListener!!)
                }
            }

            override fun onServiceLost(serviceInfo: NsdServiceInfo) {
                Log.d(TAG, "Service lost: ${serviceInfo.serviceName}")
            }

            override fun onDiscoveryStopped(serviceType: String) {
                Log.d(TAG, "Discovery stopped: $serviceType")
            }

            override fun onStartDiscoveryFailed(serviceType: String, errorCode: Int) {
                Log.e(TAG, "Start discovery failed: $errorCode")
                callback.onError("Discovery start failed: $errorCode")
            }

            override fun onStopDiscoveryFailed(serviceType: String, errorCode: Int) {
                Log.e(TAG, "Stop discovery failed: $errorCode")
            }
        }

        nsdManager.discoverServices(serviceType, NsdManager.PROTOCOL_DNS_SD, discoveryListener!!)
    }

    fun stop() {
        discoveryListener?.let { nsdManager.stopServiceDiscovery(it) }
        discoveryListener = null
        resolveListener = null
    }

    private inner class ResolveListener(private val callback: Callback) : NsdManager.ResolveListener {
        override fun onResolveFailed(serviceInfo: NsdServiceInfo, errorCode: Int) {
            Log.e(TAG, "Resolve failed: $errorCode")
            callback.onError("Resolve failed: $errorCode")
        }

        override fun onServiceResolved(serviceInfo: NsdServiceInfo) {
            Log.d(TAG, "Service resolved: ${serviceInfo.host}:${serviceInfo.port}")
            serviceInfo.host?.let { address ->
                callback.onFound(address, serviceInfo.port)
            } ?: callback.onError("No host address")
        }
    }

    companion object {
        private const val TAG = "TvDiscovery"
    }
}