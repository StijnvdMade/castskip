package nl.steen.castskip

import android.content.Context
import android.net.nsd.NsdManager
import android.net.nsd.NsdServiceInfo
import android.os.Build
import android.os.Handler
import android.os.Looper
import io.flutter.plugin.common.MethodChannel
import java.net.Inet4Address
import java.util.ArrayDeque

/** One bounded, user-initiated DNS-SD search. Android owns the multicast sockets. */
@Suppress("DEPRECATION")
internal class CastDiscovery(context: Context) {
    private val manager = context.getSystemService(NsdManager::class.java)
    private val main = Handler(Looper.getMainLooper())
    private var current: Search? = null

    fun start(result: MethodChannel.Result) {
        cancel()
        val search = Search(result)
        current = search
        try {
            manager.discoverServices("_googlecast._tcp.", NsdManager.PROTOCOL_DNS_SD, search)
            main.postDelayed({ search.finish() }, 6000)
        } catch (_: RuntimeException) {
            search.finish(failed = true)
        }
    }

    fun cancel() = current?.finish()

    private inner class Search(val result: MethodChannel.Result) : NsdManager.DiscoveryListener {
        private val found = linkedMapOf<String, Map<String, String>>()
        private val known = mutableMapOf<String, NsdServiceInfo>()
        private val queue = ArrayDeque<NsdServiceInfo>()
        private var resolving = false

        fun finish(failed: Boolean = false) {
            if (current !== this) return
            current = null
            main.removeCallbacksAndMessages(null)
            runCatching { manager.stopServiceDiscovery(this) }
            if (failed) result.error("nsd", "Zoeken is mislukt.", null)
            else result.success(found.values.toList())
        }

        override fun onDiscoveryStarted(type: String) {}
        override fun onDiscoveryStopped(type: String) {}
        override fun onStopDiscoveryFailed(type: String, code: Int) {}
        override fun onStartDiscoveryFailed(type: String, code: Int) {
            main.post { finish(failed = true) }
        }

        override fun onServiceLost(service: NsdServiceInfo) {
            main.post {
                known.remove(service.serviceName)
                found.remove(service.serviceName)
            }
        }

        override fun onServiceFound(service: NsdServiceInfo) {
            main.post {
                if (current !== this || known.size >= 64 || known.containsKey(service.serviceName)) return@post
                known[service.serviceName] = service
                queue.add(service)
                next()
            }
        }

        // Older Android versions reject concurrent resolveService calls.
        private fun next() {
            if (current !== this || resolving) return
            val item = queue.poll() ?: return
            resolving = true
            val listener = object : NsdManager.ResolveListener {
                override fun onResolveFailed(service: NsdServiceInfo, code: Int) {
                    main.post { resolving = false; next() }
                }
                override fun onServiceResolved(service: NsdServiceInfo) {
                    main.post {
                        if (current !== this@Search) return@post
                        if (known[item.serviceName] === item && service.port == 8009) {
                            val addresses = if (Build.VERSION.SDK_INT >= 34) service.hostAddresses
                                else listOfNotNull(service.host)
                            val address = addresses.firstOrNull { it is Inet4Address && it.isSiteLocalAddress }
                            val ip = address?.hostAddress
                            if (ip != null) {
                                val name = service.attributes["fn"]?.toString(Charsets.UTF_8)
                                    ?.trim()?.takeIf { it.isNotBlank() } ?: service.serviceName
                                found[item.serviceName] = mapOf("name" to name.take(80), "ip" to ip)
                            }
                        }
                        resolving = false
                        next()
                    }
                }
            }
            try {
                manager.resolveService(item, listener)
            } catch (_: RuntimeException) {
                listener.onResolveFailed(item, -1)
            }
        }
    }
}
