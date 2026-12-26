package com.motionplay.phone

import android.content.Context
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.net.NetworkRequest
import android.util.Log

/**
 * Tracks the Wi-Fi network, so poses go to the TV over Wi-Fi even when the default network is
 * mobile data (Wi-Fi without internet) or a VPN. [onChanged] runs on a binder thread.
 */
class WifiNetwork(context: Context, private val onChanged: (Network?) -> Unit) {
    private val connectivity = context.applicationContext.getSystemService(ConnectivityManager::class.java)
    private var callback: ConnectivityManager.NetworkCallback? = null

    @Volatile var network: Network? = null
        private set

    fun start() {
        if (callback != null) return
        val request = NetworkRequest.Builder()
            .addTransportType(NetworkCapabilities.TRANSPORT_WIFI)
            .removeCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET)
            .build()
        val cb = object : ConnectivityManager.NetworkCallback() {
            override fun onAvailable(n: Network) {
                network = n
                onChanged(n)
            }

            override fun onLost(n: Network) {
                if (network == n) {
                    network = null
                    onChanged(null)
                }
            }
        }
        runCatching { connectivity.registerNetworkCallback(request, cb) }
            .onSuccess { callback = cb }
            .onFailure { Log.w(TAG, "Could not watch the Wi-Fi network", it) }
    }

    fun stop() {
        callback?.let { cb -> runCatching { connectivity.unregisterNetworkCallback(cb) } }
        callback = null
        network = null
    }

    private companion object {
        const val TAG = "WifiNetwork"
    }
}
