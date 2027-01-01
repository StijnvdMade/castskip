package nl.steen.castskip

import android.Manifest
import android.app.ActivityManager
import android.app.NotificationManager
import android.content.Context
import android.content.Intent
import android.content.pm.PackageManager
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel

// Accessed only from Android's main looper. No references to a detached UI.
internal object MonitorBridge {
    var visible = false
    var ui: MethodChannel? = null
    var service: MonitorService? = null
    var last: Map<*, *>? = null

    fun publish(snapshot: Map<*, *>) {
        last = snapshot
        if (visible) ui?.invokeMethod("state", snapshot)
    }

    fun settings(context: Context): Map<String, Any?> {
        val prefs = context.getSharedPreferences("castskip", Context.MODE_PRIVATE)
        return mapOf(
            "ip" to prefs.getString("ip", "10.0.0.2"),
            "automatic" to prefs.getBoolean("automatic", false),
            "restoreMonitor" to prefs.getBoolean("restoreMonitor", false),
            "diagnosis" to prefs.getBoolean("diagnosis", false),
            "reload" to prefs.getBoolean("reload", false),
            "delay" to prefs.getInt("delay", 2),
            "attempts" to prefs.getInt("attempts", 1),
            "sponsorOnly" to prefs.getBoolean("sponsorOnly", false),
            "autoplay" to prefs.getBoolean("autoplay", false),
            "sponsorBlock" to prefs.getBoolean("sponsorBlock", false),
            "categories" to prefs.getStringSet("categories", setOf("sponsor"))?.toList(),
            "theme" to prefs.getString("theme", "system")
        )
    }
}

class MainActivity : FlutterActivity() {
    private val prefs by lazy { getSharedPreferences("castskip", MODE_PRIVATE) }

    @Suppress("DEPRECATION")
    private fun version(): Map<String, Any?> {
        val info = packageManager.getPackageInfo(packageName, 0)
        return mapOf(
            "version" to info.versionName,
            "batteryOptimized" to !getSystemService(PowerManager::class.java).isIgnoringBatteryOptimizations(packageName),
            "backgroundRestricted" to (Build.VERSION.SDK_INT >= 28 &&
                getSystemService(ActivityManager::class.java).isBackgroundRestricted),
            "build" to info.versionCode,
            "autoUpdates" to prefs.getBoolean("autoUpdates", true),
            "lastCheck" to prefs.getLong("lastCheck", 0L),
            "latest" to prefs.getString("latest", null)
        )
    }

    private fun openLink(link: String?) {
        val repo = "https://github.com/StijnvdMade/castskip"
        val url = when (link) {
            "linkedin" -> "https://www.linkedin.com/in/stijn-van-der-made-378aa71a1/"
            "repo" -> repo
            "releases" -> "$repo/releases"
            else -> {
                require(link != null && Regex("""v[0-9]+[.][0-9]+[.][0-9]+(-build[.][0-9]+)?""").matches(link))
                "$repo/releases/tag/$link"
            }
        }
        startActivity(Intent(Intent.ACTION_VIEW, Uri.parse(url)))
    }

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
                    "openLink" -> {
                        openLink(call.arguments as? String)
                        result.success(null)
                    }
                    "autoUpdates" -> {
                        prefs.edit().putBoolean("autoUpdates", call.arguments == true).apply()
                        result.success(null)
                    }
                    "updateCache" -> {
                        prefs.edit().putLong("lastCheck", System.currentTimeMillis())
                            .putString("latest", call.arguments as? String).apply()
                        result.success(null)
                    }
                    "restore" -> result.success(mapOf(
                        "app" to version(),
                        "settings" to MonitorBridge.settings(this),
                        "state" to MonitorBridge.last
                    ))
                    "save" -> {
                        getSharedPreferences("castskip", MODE_PRIVATE).edit()
                            .putString("ip", call.argument<String>("ip"))
                            .putBoolean("automatic", call.argument<Boolean>("automatic") == true)
                            .putBoolean("restoreMonitor", call.argument<Boolean>("restoreMonitor") == true)
                            .putBoolean("diagnosis", call.argument<Boolean>("diagnosis") == true)
                            .putBoolean("reload", call.argument<Boolean>("reload") == true)
                            .putInt("delay", call.argument<Int>("delay") ?: 2)
                            .putInt("attempts", call.argument<Int>("attempts") ?: 1)
                            .putBoolean("sponsorOnly", call.argument<Boolean>("sponsorOnly") == true)
                            .putBoolean("autoplay", call.argument<Boolean>("autoplay") == true)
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
                    "media" -> {
                        val service = MonitorBridge.service
                        val request = call.arguments as? Map<*, *>
                        if (service != null && request != null) service.media(request, result)
                        else result.success(false)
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

    override fun onStart() {
        super.onStart()
        MonitorBridge.visible = true
        MonitorBridge.service?.visibility(true)
    }

    override fun onStop() {
        if (MonitorBridge.ui === channel) {
            MonitorBridge.visible = false
            MonitorBridge.service?.visibility(false)
        }
        super.onStop()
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
