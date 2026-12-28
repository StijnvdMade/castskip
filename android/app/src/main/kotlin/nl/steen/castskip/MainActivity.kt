package nl.steen.castskip

import android.Manifest
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Accessed only from Android's main looper. No references to a detached UI.
internal object MonitorBridge {
    var ui: MethodChannel? = null
    var service: MonitorService? = null
    var last: Map<*, *>? = null

    fun publish(snapshot: Map<*, *>) {
        last = snapshot
        ui?.invokeMethod("state", snapshot)
    }

    fun settings(context: Context): Map<String, Any?> {
        val prefs = context.getSharedPreferences("castskip", Context.MODE_PRIVATE)
        return mapOf(
            "ip" to prefs.getString("ip", "10.0.0.2"),
            "automatic" to prefs.getBoolean("automatic", false),
            "diagnosis" to prefs.getBoolean("diagnosis", false),
            "reload" to prefs.getBoolean("reload", false),
            "delay" to prefs.getInt("delay", 1),
            "sponsorBlock" to prefs.getBoolean("sponsorBlock", false),
            "categories" to prefs.getStringSet("categories", setOf("sponsor"))?.toList(),
            "theme" to prefs.getString("theme", "system")
        )
    }
}

class MainActivity : FlutterActivity() {
    private val discovery by lazy { CastDiscovery(applicationContext) }
    private var channel: MethodChannel? = null
    private var permissionResult: MethodChannel.Result? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "castskip/control")
        MonitorBridge.ui = channel
        channel?.setMethodCallHandler { call, result ->
            try {
                when (call.method) {
                    "discover" -> discovery.start(result)
                    "cancelDiscovery" -> {
                        discovery.cancel()
                        result.success(null)
                    }
                    "restore" -> result.success(mapOf(
                        "settings" to MonitorBridge.settings(this),
                        "state" to MonitorBridge.last
                    ))
                    "save" -> {
                        getSharedPreferences("castskip", MODE_PRIVATE).edit()
                            .putString("ip", call.argument<String>("ip"))
                            .putBoolean("automatic", call.argument<Boolean>("automatic") == true)
                            .putBoolean("diagnosis", call.argument<Boolean>("diagnosis") == true)
                            .putBoolean("reload", call.argument<Boolean>("reload") == true)
                            .putInt("delay", call.argument<Int>("delay") ?: 1)
                            .putBoolean("sponsorBlock", call.argument<Boolean>("sponsorBlock") == true)
                            .putStringSet("categories", call.argument<List<String>>("categories")?.toSet())
                            .putString("theme", call.argument<String>("theme")).apply()
                        MonitorBridge.service?.configure()
                        result.success(null)
                    }
                    "permission" -> {
                        if (Build.VERSION.SDK_INT >= 33 &&
                            checkSelfPermission(Manifest.permission.POST_NOTIFICATIONS) != PackageManager.PERMISSION_GRANTED) {
                            if (permissionResult != null) return@setMethodCallHandler result.success(false)
                            permissionResult = result
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 81)
                        } else {
                            result.success(getSystemService(NotificationManager::class.java).areNotificationsEnabled())
                        }
                    }
                    "settings" -> {
                        startActivity(Intent(Settings.ACTION_APPLICATION_DETAILS_SETTINGS, Uri.parse("package:$packageName")))
                        result.success(null)
                    }
                    "start" -> {
                        if (MonitorBridge.service == null) {
                            val intent = Intent(this, MonitorService::class.java).setAction("start")
                            if (Build.VERSION.SDK_INT >= 26) startForegroundService(intent) else startService(intent)
                        }
                        result.success(null)
                    }
                    "stop" -> {
                        MonitorBridge.service?.stopMonitoring()
                        result.success(null)
                    }
                    "skip" -> {
                        MonitorBridge.service?.skip(call.arguments as? Int)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            } catch (_: RuntimeException) {
                result.error("android", "Android kon de actie niet uitvoeren.", null)
            }
        }
    }

    override fun onRequestPermissionsResult(code: Int, permissions: Array<out String>, results: IntArray) {
        super.onRequestPermissionsResult(code, permissions, results)
        if (code == 81) {
            permissionResult?.success(results.firstOrNull() == PackageManager.PERMISSION_GRANTED)
            permissionResult = null
        }
    }

    override fun cleanUpFlutterEngine(flutterEngine: FlutterEngine) {
        discovery.cancel()
        if (MonitorBridge.ui === channel) MonitorBridge.ui = null
        channel?.setMethodCallHandler(null)
        channel = null
        permissionResult = null
        super.cleanUpFlutterEngine(flutterEngine)
    }
}
