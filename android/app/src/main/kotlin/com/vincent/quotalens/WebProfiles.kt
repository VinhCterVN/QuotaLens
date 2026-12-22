package com.vincent.quotalens

import android.webkit.CookieManager
import android.webkit.WebStorage
import androidx.webkit.ProfileStore
import androidx.webkit.WebViewCompat
import androidx.webkit.WebViewFeature
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import io.flutter.plugins.webviewflutter.WebViewFlutterAndroidExternalApi

/** Gives each signed-in account its own WebView cookies and storage. */
object WebProfiles {
    private const val PREFIX = "account-"

    private val supported get() = WebViewFeature.isFeatureSupported(WebViewFeature.MULTI_PROFILE)

    @Suppress("DEPRECATION") // The replacement needs a plugin binding; this handler has only the engine.
    fun handle(call: MethodCall, result: MethodChannel.Result, engine: FlutterEngine): Boolean {
        try {
            when (call.method) {
                "profilesSupported" -> result.success(supported)
                "useProfile" -> {
                    val view = call.argument<Number>("view")
                        ?.let { WebViewFlutterAndroidExternalApi.getWebView(engine, it.toLong()) }
                    val profile = call.argument<String>("profile")
                    if (view == null || profile == null || !supported) result.success(false)
                    else {
                        WebViewCompat.setProfile(view, profile)
                        result.success(true)
                    }
                }
                "clearProfile" -> clear(call.arguments as? String) { result.success(null) }
                "pruneProfiles" -> {
                    prune((call.arguments as? List<*>).orEmpty())
                    result.success(null)
                }
                else -> return false
            }
        } catch (error: Exception) {
            result.error("PROFILE", error.javaClass.simpleName, null)
        }
        return true
    }

    private fun clear(name: String?, done: () -> Unit) {
        val profile = name?.let { ProfileStore.getInstance().getOrCreateProfile(it) }
        val cookies = profile?.cookieManager ?: CookieManager.getInstance()
        (profile?.webStorage ?: WebStorage.getInstance()).deleteAllData()
        cookies.removeAllCookies {
            cookies.flush()
            done()
        }
    }

    private fun prune(keep: List<*>) {
        if (!supported) return
        val store = ProfileStore.getInstance()
        for (name in store.allProfileNames) {
            // A profile already open in this process cannot be deleted until the next launch.
            if (name.startsWith(PREFIX) && name !in keep) runCatching { store.deleteProfile(name) }
        }
    }
}
