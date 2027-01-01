package nl.steen.castskip

import android.app.Notification
import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.pm.ServiceInfo
import android.net.ConnectivityManager
import android.net.Network
import android.net.wifi.WifiManager
import android.os.Build
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import android.os.PowerManager
import android.os.SystemClock
import io.flutter.FlutterInjector
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/** Owns exactly one headless Dart engine, independent of FlutterActivity. */
class MonitorService : Service() {
    // Keep only an elapsed-time deadline, without video or wall-clock data.
    private val preferences by lazy { getSharedPreferences("castskip", MODE_PRIVATE) }
    private fun reloadDeadlines(now: Long): List<Long> {
        val old = preferences.getLong("reloadAfter", 0L)
        val saved = preferences.getStringSet("reloadDeadlines", emptySet()).orEmpty()
        return (saved.mapNotNull { it.toLongOrNull() } + old)
            .filter { it - now in 1L..60_000L }.sorted().takeLast(5)
    }

    private val handler = Handler(Looper.getMainLooper())
    private var engine: FlutterEngine? = null
    private var worker: MethodChannel? = null
    private var awake: PowerManager.WakeLock? = null
    private var wifi: WifiManager.WifiLock? = null
    private var ready = false
    private var stopping = false
    private val notifications by lazy { getSystemService(NotificationManager::class.java) }
    private val channelId = "castskip_monitor"
    private val notificationId = 31082
    private val identity = java.util.UUID.randomUUID().toString()

    override fun onBind(intent: Intent?): IBinder? = null

    private var allowRestore = false
    private var restored = false
    private val connectivity by lazy { getSystemService(ConnectivityManager::class.java) }
    private var observing = false
    private val network = object : ConnectivityManager.NetworkCallback() {
        private var blocked = false

        override fun onAvailable(network: Network) {
            notifyRestored()
        }

        override fun onBlockedStatusChanged(network: Network, blocked: Boolean) {
            if (this.blocked && !blocked) notifyRestored()
            this.blocked = blocked
        }

        private fun notifyRestored() {
            handler.post {
                if (ready && !stopping && MonitorBridge.service === this@MonitorService) {
                    worker?.invokeMethod("networkRestored", null)
                }
            }
        }
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val optedIn = preferences.getBoolean("restoreMonitor", false)
        val restore = intent == null && optedIn && preferences.getBoolean("monitorActive", false)
        when {
            (intent?.action == "start" || restore) && engine == null && !stopping -> {
                allowRestore = optedIn
                restored = restore
                preferences.edit().putBoolean("monitorActive", allowRestore).apply()
                try {
                    startMonitoring()
                } catch (_: Exception) {
                    fail()
                }
            }
            engine == null -> stopSelf()
            intent?.getStringExtra("owner") != identity -> Unit
            intent.action == "stop" -> stopMonitoring()
            intent.action == "skip" -> skip(intent.getIntExtra("offer", -1))
        }
        // Never replay a notification action. Only Android can recreate
        // the previously started service with a null intent.
        return if (!stopping && engine != null && allowRestore && optedIn) START_STICKY
            else START_NOT_STICKY
    }

    @Suppress("DEPRECATION")
    private fun startMonitoring() {
        MonitorBridge.service = this
        if (Build.VERSION.SDK_INT >= 26) {
            notifications.createNotificationChannel(
                NotificationChannel(channelId, "CastSkip-monitor", NotificationManager.IMPORTANCE_LOW)
            )
        }
        val starting = state("connecting", "Monitor starten", true)
        val note = notification(starting)
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(notificationId, note, ServiceInfo.FOREGROUND_SERVICE_TYPE_CONNECTED_DEVICE)
        } else {
            startForeground(notificationId, note)
        }
        MonitorBridge.publish(starting)
        try {
            connectivity.registerDefaultNetworkCallback(network)
            observing = true
        } catch (_: RuntimeException) {
            // Timed reconnects also work on devices that refuse callbacks.
        }

        awake = getSystemService(PowerManager::class.java)
            .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "CastSkip:monitor")
        awake?.acquire()
        wifi = applicationContext.getSystemService(WifiManager::class.java)
            .createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "CastSkip:cast")
        wifi?.acquire()

        val flutter = FlutterEngine(applicationContext)
        engine = flutter
        worker = MethodChannel(flutter.dartExecutor.binaryMessenger, "castskip/worker")
        worker?.setMethodCallHandler { call, result ->
            when (call.method) {
                "cooldowns" -> {
                    val now = SystemClock.elapsedRealtime()
                    result.success(reloadDeadlines(now).map { it - now })
                }
                "reloadAttempt" -> {
                    val now = SystemClock.elapsedRealtime()
                    val deadlines = reloadDeadlines(now) + (now + 60_000)
                    preferences.edit().remove("reloadAfter")
                        .putStringSet("reloadDeadlines", deadlines.map { it.toString() }.toSet()).apply()
                    result.success(null)
                }
                "ready" -> {
                    ready = true
                    result.success(if (stopping) null else MonitorBridge.settings(this) +
                        mapOf("mediaVisible" to MonitorBridge.visible, "restored" to restored))
                }
                "state" -> {
                    val snapshot = call.arguments as Map<*, *>
                    result.success(null)
                    if (snapshot["running"] != true) {
                        finish(snapshot)
                    } else if (!stopping) {
                        val last = MonitorBridge.last
                        MonitorBridge.publish(snapshot)
                        if (last != null && last["detail"] == snapshot["detail"] &&
                            last["title"] == snapshot["title"] && last["offer"] == snapshot["offer"]) {
                            return@setMethodCallHandler
                        }
                        try {
                            notifications.notify(notificationId, notification(snapshot))
                        } catch (_: SecurityException) {
                            fail()
                        }
                    }
                }
                else -> result.notImplemented()
            }
        }
        val bundle = FlutterInjector.instance().flutterLoader().findAppBundlePath()
        flutter.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint(bundle, "monitorMain"))
        handler.postDelayed({ if (!ready) fail() }, 15000)
    }

    fun visibility(visible: Boolean) {
        if (ready && !stopping) worker?.invokeMethod("visible", visible)
    }

    fun media(request: Map<*, *>, result: MethodChannel.Result) {
        val active = worker
        if (!ready || stopping || active == null || !MonitorBridge.visible) {
            result.success(false)
            return
        }
        active.invokeMethod("media", request, result)
    }

    fun configure() {
        if (ready && !stopping) worker?.invokeMethod("configure", MonitorBridge.settings(this))
    }

    fun skip(offer: Int?) {
        if (ready && !stopping && offer != null && offer == MonitorBridge.last?.get("offer")) {
            worker?.invokeMethod("skip", offer)
        }
    }

    fun stopMonitoring() {
        if (stopping) return
        stopping = true
        preferences.edit().remove("monitorActive").apply()
        if (ready) worker?.invokeMethod("stop", null)
        handler.postDelayed({ finish(state("idle", "Monitor gestopt.", false)) }, if (ready) 1500L else 0L)
    }

    private fun state(phase: String, message: String, running: Boolean): Map<String, Any?> = mapOf(
        "phase" to phase, "title" to message, "detail" to message, "running" to running,
        "log" to (MonitorBridge.last?.get("log") ?: emptyList<String>()),
        "sent" to (if (running) 0 else MonitorBridge.last?.get("sent") ?: 0),
        "reloads" to (if (running) 0 else MonitorBridge.last?.get("reloads") ?: 0),
        "seeks" to (if (running) 0 else MonitorBridge.last?.get("seeks") ?: 0)
    )

    private fun fail() = finish(state("error", "Achtergrondservice mislukt. Controleer de Android-instellingen.", false))

    private fun finish(snapshot: Map<*, *>) {
        if (MonitorBridge.service !== this) return
        stopping = true
        preferences.edit().remove("monitorActive").apply()
        handler.removeCallbacksAndMessages(null)
        MonitorBridge.publish(snapshot)
        stopForeground(STOP_FOREGROUND_REMOVE)
        stopSelf()
    }

    override fun onDestroy() {
        stopping = true
        if (observing) {
            try {
                connectivity.unregisterNetworkCallback(network)
            } catch (_: RuntimeException) {
                // Already removed by the system.
            }
            observing = false
        }
        handler.removeCallbacksAndMessages(null)
        if (MonitorBridge.service === this) {
            MonitorBridge.service = null
            if (MonitorBridge.last?.get("running") == true) {
                MonitorBridge.publish(state("idle", "Android heeft de monitor gestopt.", false))
            }
        }
        if (wifi?.isHeld == true) wifi?.release()
        if (awake?.isHeld == true) awake?.release()
        worker?.setMethodCallHandler(null)
        engine?.destroy()
        super.onDestroy()
    }

    @Suppress("DEPRECATION")
    private fun notification(snapshot: Map<*, *>): Notification {
        val flags = PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        fun action(name: String, offer: Int, label: String): Notification.Action {
            val intent = Intent(this, MonitorService::class.java).setAction(name)
                .putExtra("owner", identity).putExtra("offer", offer)
            val pending = PendingIntent.getService(this, offer, intent, flags)
            return Notification.Action.Builder(null, label, pending).build()
        }
        val open = PendingIntent.getActivity(this, 0,
            Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP), flags)
        val builder = if (Build.VERSION.SDK_INT >= 26) Notification.Builder(this, channelId)
            else Notification.Builder(this)
        builder.setSmallIcon(R.drawable.ic_monitor)
            .setContentTitle("CastSkip · ${snapshot["title"]}")
            .setContentText(snapshot["detail"] as? String)
            .setContentIntent(open)
            .setOnlyAlertOnce(true)
            .setOngoing(true)
            .setShowWhen(false)
        if (Build.VERSION.SDK_INT >= 31) {
            builder.setForegroundServiceBehavior(Notification.FOREGROUND_SERVICE_IMMEDIATE)
        }
        (snapshot["offer"] as? Int)?.let { builder.addAction(action("skip", it, "Overslaan")) }
        builder.addAction(action("stop", 0, "Stop"))
        return builder.build()
    }
}
