package com.devswire.hello_app

import android.content.Context
import android.net.*
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodChannel

// The retained Flutter engine can outlive the activity that started it.
internal object NetworkWatch {
    private val main = Handler(Looper.getMainLooper())
    private var callback: ConnectivityManager.NetworkCallback? = null

    fun watch(context: Context, channel: MethodChannel, enable: Boolean) {
        val manager = context.getSystemService(ConnectivityManager::class.java)
        callback?.let { runCatching { manager.unregisterNetworkCallback(it) } }
        callback = null
        if (!enable) return

        // Read on the main thread after each callback, including events for the
        // previous default network that may arrive after a handover.
        fun snapshot(): Triple<Network, Boolean, Set<LinkAddress>>? {
            val network = manager.activeNetwork ?: return null
            val validated = manager.getNetworkCapabilities(network)
                ?.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED) == true
            return Triple(network, validated,
                manager.getLinkProperties(network)?.linkAddresses.orEmpty().toSet())
        }
        var previous = snapshot()
        val listener = object : ConnectivityManager.NetworkCallback() {
            private fun refresh() {
                main.post {
                    if (callback !== this) return@post
                    val current = snapshot()
                    if (current != previous) {
                        previous = current
                        channel.invokeMethod("networkChanged", current != null)
                    }
                }
            }
            override fun onAvailable(network: Network) = refresh()
            override fun onLost(network: Network) = refresh()
            override fun onCapabilitiesChanged(network: Network, caps: NetworkCapabilities) = refresh()
            override fun onLinkPropertiesChanged(network: Network, properties: LinkProperties) = refresh()
        }
        if (Build.VERSION.SDK_INT >= 24) {
            manager.registerDefaultNetworkCallback(listener)
        } else {
            manager.registerNetworkCallback(NetworkRequest.Builder()
                .addCapability(NetworkCapabilities.NET_CAPABILITY_INTERNET).build(), listener)
        }
        callback = listener
    }
}
