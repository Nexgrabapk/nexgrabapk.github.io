package com.wsnex.nexgrab

import android.content.Intent
import android.os.Bundle
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import android.content.Context

class MainActivity : FlutterActivity() {
    // Engine app ke saath rehta hai (NexEngine): screen band ho ya Android usay hata de, downloads chalte rehte hain
    override fun provideFlutterEngine(context: Context): FlutterEngine = NexEngine.ensure(context)

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun onDestroy() {
        if (NexEngine.host?.get() === this) NexEngine.host = null
        super.onDestroy()
    }

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        // Saare channels NexEngine mein (engine ke saath ek dafa)
    }

    private val hooked = java.util.WeakHashMap<android.webkit.WebView, Boolean>()

    internal fun hookWebViews(v: android.view.View?) {
        when (v) {
            is android.webkit.WebView -> if (hooked[v] != true) {
                hooked[v] = true
                v.setDownloadListener { url, ua, cd, mime, len ->
                    val name = try { android.webkit.URLUtil.guessFileName(url, cd, mime) } catch (_: Throwable) { "" }
                    val cookie = try { android.webkit.CookieManager.getInstance().getCookie(url) ?: "" } catch (_: Throwable) { "" }
                    NexEngine.bgCh?.invokeMethod("webDownload", mapOf(
                        "url" to url, "ua" to (ua ?: ""), "name" to name, "mime" to (mime ?: ""),
                        "size" to len, "cookie" to cookie, "referer" to (v.url ?: "")))
                }
            }
            is android.view.ViewGroup -> for (i in 0 until v.childCount) hookWebViews(v.getChildAt(i))
            else -> {}
        }
    }

    // Login cookies foran disk par (app band / update ho to accounts na niklein)
    override fun onPause() {
        super.onPause()
        try { android.webkit.CookieManager.getInstance().flush() } catch (_: Throwable) {}
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        NexEngine.host = java.lang.ref.WeakReference(this)
        super.onCreate(savedInstanceState)
        readIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        readIntent(intent)
        val text = NexEngine.sharedText
        if (text != null) {
            NexEngine.shareChannel?.invokeMethod("shared", text)
            NexEngine.sharedText = null
        }
    }

    private fun readIntent(i: Intent?) {
        if (i == null) return
        if (i.action == Intent.ACTION_SEND && (i.type ?: "").startsWith("text/")) {
            NexEngine.sharedText = i.getStringExtra(Intent.EXTRA_TEXT)
        }
    }
}
