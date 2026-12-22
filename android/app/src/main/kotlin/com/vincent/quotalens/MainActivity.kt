package com.vincent.quotalens

import android.appwidget.AppWidgetManager
import android.Manifest
import android.content.ComponentName
import android.net.ConnectivityManager
import android.net.Network
import android.net.NetworkCapabilities
import android.os.Build
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONObject

class MainActivity : FlutterActivity() {
    private var channel: MethodChannel? = null
    private var watchingNetwork = false
    private val networkCallback = object : ConnectivityManager.NetworkCallback() {
        private var wasValidated = false

        override fun onCapabilitiesChanged(network: Network, capabilities: NetworkCapabilities) {
            val validated = capabilities.hasCapability(NetworkCapabilities.NET_CAPABILITY_VALIDATED)
            if (validated && !wasValidated) runOnUiThread { channel?.invokeMethod("networkAvailable", null) }
            wasValidated = validated
        }

        override fun onLost(network: Network) {
            wasValidated = false
        }
    }

    override fun onStart() {
        super.onStart()
        if (!watchingNetwork) {
            getSystemService(ConnectivityManager::class.java).registerDefaultNetworkCallback(networkCallback)
            watchingNetwork = true
        }
    }

    override fun onStop() {
        if (watchingNetwork) {
            getSystemService(ConnectivityManager::class.java).unregisterNetworkCallback(networkCallback)
            watchingNetwork = false
        }
        super.onStop()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        channel = MethodChannel(flutterEngine.dartExecutor.binaryMessenger, "dev.quotalens/launcher")
                // Left over from the removed desktop companion pairing.
        deleteSharedPreferences("FlutterSecureStorage")
        channel?.setMethodCallHandler { call, result ->
                if (WebProfiles.handle(call, result, flutterEngine)) return@setMethodCallHandler
                when (call.method) {
                    "update" -> {
                        val data = call.arguments as? Map<*, *>
                        if (data == null) {
                            result.error("INVALID_ARGUMENT", "Expected a widget snapshot.", null)
                        } else {
                            QuotaWidget.save(this, JSONObject(data))
                            result.success(null)
                        }
                    }
                    "pin" -> {
                        val widget = when (call.arguments as? String) {
                                                        "strip" -> StripQuotaWidget::class.java
                            "small" -> SmallQuotaWidget::class.java
                            "medium" -> MediumQuotaWidget::class.java
                            "large" -> LargeQuotaWidget::class.java
                            else -> null
                        }
                        val manager = AppWidgetManager.getInstance(this)
                        result.success(
                            widget != null && Build.VERSION.SDK_INT >= Build.VERSION_CODES.O &&
                                manager.isRequestPinAppWidgetSupported &&
                                manager.requestPinAppWidget(ComponentName(this, widget), null, null)
                        )
                    }
                    "openAntigravity" -> {
                        val intent = packageManager.getLaunchIntentForPackage("com.google.android.apps.antigravity")
                        if (intent != null) startActivity(intent)
                        result.success(intent != null)
                    }
                    "requestNotifications" -> {
                        if (Build.VERSION.SDK_INT >= 33) {
                            requestPermissions(arrayOf(Manifest.permission.POST_NOTIFICATIONS), 610)
                        }
                        result.success(null)
                    }
                    "notificationsAllowed" -> result.success(QuotaNative.notificationsAllowed(this))
                    "notify" -> {
                        QuotaNative.notify(this, call.argument<String>("id").orEmpty(),
                            call.argument<String>("title").orEmpty(), call.argument<String>("body").orEmpty())
                        result.success(null)
                    }
                    "schedule" -> {
                        QuotaSyncJob.schedule(this, call.argument<Boolean>("enabled") == true,
                            call.argument<Int>("minutes") ?: 30)
                        result.success(null)
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
