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

    private var oldResult: io.flutter.plugin.common.MethodChannel.Result? = null

    internal fun pickOldFolder(r: io.flutter.plugin.common.MethodChannel.Result) {
        oldResult?.success(null)
        oldResult = r
        val i = Intent(Intent.ACTION_OPEN_DOCUMENT_TREE)
        if (android.os.Build.VERSION.SDK_INT >= 26) {
            i.putExtra(android.provider.DocumentsContract.EXTRA_INITIAL_URI, android.provider.DocumentsContract.buildDocumentUri(
                "com.android.externalstorage.documents", "primary:Download/NexGrab"))
        }
        try { startActivityForResult(i, 7301) } catch (_: Throwable) { oldResult = null; r.success(null) }
    }

    @Deprecated("FlutterActivity")
    override fun onActivityResult(requestCode: Int, resultCode: Int, data: Intent?) {
        if (requestCode != 7301) { super.onActivityResult(requestCode, resultCode, data); return }
        val r = oldResult ?: return
        oldResult = null
        val u = data?.data
        try {
            if (resultCode == RESULT_OK && u != null) contentResolver.takePersistableUriPermission(u,
                Intent.FLAG_GRANT_READ_URI_PERMISSION or Intent.FLAG_GRANT_WRITE_URI_PERMISSION)
            r.success(OldFiles.list(this))
        } catch (_: Throwable) { r.success(null) }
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

    override fun onStart() {
        super.onStart()
        NexEngine.visible = true
    }

    override fun onStop() {
        NexEngine.visible = false
        super.onStop()
    }

    // Login cookies foran disk par (app band / update ho to accounts na niklein)
    override fun onPause() {
        super.onPause()
        try { android.webkit.CookieManager.getInstance().flush() } catch (_: Throwable) {}
    }

    override fun onCreate(savedInstanceState: Bundle?) {
        NexEngine.host = java.lang.ref.WeakReference(this)
        super.onCreate(savedInstanceState)
        // Screen dobara bani (phone ne band ki thi): purana share dobara na chale
        if (savedInstanceState == null) readIntent(intent)
        NexEngine.giveShared()
        Places.shareTarget(applicationContext)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        readIntent(intent)
        setIntent(intent)
        NexEngine.giveShared()
    }

    private fun readIntent(i: Intent?) {
        if (i == null || (i.flags and Intent.FLAG_ACTIVITY_LAUNCHED_FROM_HISTORY) != 0) return
        if (i.action == Intent.ACTION_SEND && (i.type ?: "").startsWith("text/")) {
            NexEngine.sharedText = i.getStringExtra(Intent.EXTRA_TEXT)
        }
    }
}
