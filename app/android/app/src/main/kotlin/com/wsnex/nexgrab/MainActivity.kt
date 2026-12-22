package com.wsnex.nexgrab

import android.content.Intent
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.PowerManager
import android.provider.Settings
import android.os.Build
import android.os.Bundle
import androidx.core.content.ContextCompat
import androidx.webkit.ProxyConfig
import androidx.webkit.ProxyController
import androidx.webkit.WebViewFeature
import io.flutter.embedding.android.FlutterActivity
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import android.content.Context
import io.flutter.plugin.common.MethodChannel

class MainActivity : FlutterActivity() {
    companion object {
        private const val ENGINE = "nexgrab_main"
        // Ye sab app ke saath zinda (activity ke saath nahi): app band ho / system screen hata de, downloads chalte rahein
        @Volatile private var ytBridge: YtDlpBridge? = null
        @Volatile private var torBridge: TorBridge? = null
        @Volatile private var bgCh: MethodChannel? = null
        @Volatile private var host: java.lang.ref.WeakReference<MainActivity>? = null
    }

    /**
     * Asal wajah "app band / doosri app kholo to download ruk jata": Flutter ka engine screen (activity) ke saath
     * mar jata tha, aur downloads usi engine mein chalte hain. Ab engine app ke saath rehta hai (cache), screen
     * band ho ya Android usay hata de, engine aur downloads chalte rehte hain (notification wali service ke saath).
     */
    override fun provideFlutterEngine(context: Context): FlutterEngine {
        FlutterEngineCache.getInstance().get(ENGINE)?.let { return it }
        val e = FlutterEngine(context.applicationContext)
        io.flutter.plugins.GeneratedPluginRegistrant.registerWith(e)
        e.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        FlutterEngineCache.getInstance().put(ENGINE, e)
        return e
    }

    override fun shouldDestroyEngineWithHost(): Boolean = false

    override fun onDestroy() {
        if (host?.get() === this) host = null
        super.onDestroy()
    }

    private var sharedText: String? = null
    private var shareChannel: MethodChannel? = null
    private var tor: TorBridge? = null

    override fun configureFlutterEngine(flutterEngine: FlutterEngine) {
        super.configureFlutterEngine(flutterEngine)
        val messenger = flutterEngine.dartExecutor.binaryMessenger
        CrashLog.install(applicationContext)
        MethodChannel(messenger, "nexgrab/crash").setMethodCallHandler { call, result ->
            if (call.method == "take") result.success(CrashLog.take(applicationContext)) else result.notImplemented()
        }

        // Share -> NexGrab
        shareChannel = MethodChannel(messenger, "nexgrab/share").also { ch ->
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getShared" -> { result.success(sharedText); sharedText = null }
                    else -> result.notImplemented()
                }
            }
        }

        // Built-in Tor + browser proxy
        val torCh = MethodChannel(messenger, "nexgrab/tor")
        val bridge = torBridge ?: TorBridge(applicationContext, torCh).also { torBridge = it }
        tor = bridge
        torCh.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> { bridge.start(); result.success(bridge.status()) }
                "stop" -> { bridge.stop(); result.success(bridge.status()) }
                "status" -> result.success(bridge.status())
                "webProxy" -> setWebProxy(call.argument<Boolean>("on") == true, result)
                else -> result.notImplemented()
            }
        }

        // Phone ke andar yt-dlp
        val ytCh = MethodChannel(messenger, "nexgrab/ytdlp")
        val yt = ytBridge ?: YtDlpBridge(applicationContext, ytCh).also { ytBridge = it }
        ytCh.setMethodCallHandler { call, result -> yt.handle(call, result) }

        // Background downloads
        bgCh = MethodChannel(messenger, "nexgrab/bg")
        bgCh!!.setMethodCallHandler { call, result ->
            try {
                val app = applicationContext
                val i = Intent(app, KeepAliveService::class.java)
                when (call.method) {
                    "start" -> {
                        i.putExtra("text", call.argument<String>("text") ?: "Downloads chal rahe hain")
                        i.putExtra("title", call.argument<String>("title") ?: "NexGrab")
                        i.putExtra("progress", call.argument<Int>("progress") ?: -1)
                        if (Build.VERSION.SDK_INT >= 26) app.startForegroundService(i) else app.startService(i)
                    }
                    "stop" -> app.stopService(i)
                    // Xiaomi waghera background mein band na karein
                    "battery" -> {
                        val pm = app.getSystemService(POWER_SERVICE) as PowerManager
                        if (Build.VERSION.SDK_INT >= 23 && !pm.isIgnoringBatteryOptimizations(app.packageName)) {
                            try {
                                val a = host?.get()
                                val bi = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:${app.packageName}"))
                                if (a != null) a.startActivity(bi) else app.startActivity(bi.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK))
                            } catch (_: Throwable) {}
                        }
                    }
                    // Video ka frame -> thumbnail jpg
                    "thumb" -> {
                        val ok = try {
                            val r = android.media.MediaMetadataRetriever()
                            r.setDataSource(call.argument<String>("path"))
                            val bmp = r.getFrameAtTime(1_000_000L) ?: r.frameAtTime
                            r.release()
                            if (bmp != null) {
                                java.io.FileOutputStream(call.argument<String>("out")!!).use {
                                    bmp.compress(android.graphics.Bitmap.CompressFormat.JPEG, 80, it)
                                }
                                true
                            } else false
                        } catch (_: Throwable) { false }
                        result.success(ok); return@setMethodCallHandler
                    }
                    // Update: Android ka apna Download Manager (app band ho / doosri app khule tab bhi chalta hai)
                    "sysdl" -> {
                        val name = call.argument<String>("name")!!
                        val dir = app.getExternalFilesDir(android.os.Environment.DIRECTORY_DOWNLOADS)!!
                        java.io.File(dir, name).delete()
                        val req = android.app.DownloadManager.Request(android.net.Uri.parse(call.argument<String>("url")))
                            .setTitle(call.argument<String>("title") ?: name)
                            .setNotificationVisibility(android.app.DownloadManager.Request.VISIBILITY_VISIBLE_NOTIFY_COMPLETED)
                            .setDestinationInExternalFilesDir(app, android.os.Environment.DIRECTORY_DOWNLOADS, name)
                            .setAllowedOverMetered(true).setAllowedOverRoaming(true)
                        val dm = app.getSystemService(DOWNLOAD_SERVICE) as android.app.DownloadManager
                        result.success(dm.enqueue(req)); return@setMethodCallHandler
                    }
                    "sysdlStatus" -> {
                        val dm = app.getSystemService(DOWNLOAD_SERVICE) as android.app.DownloadManager
                        val id = (call.argument<Number>("id") ?: 0).toLong()
                        val out = HashMap<String, Any>()
                        dm.query(android.app.DownloadManager.Query().setFilterById(id))?.use { c ->
                            if (c.moveToFirst()) {
                                out["status"] = c.getInt(c.getColumnIndexOrThrow(android.app.DownloadManager.COLUMN_STATUS))
                                out["done"] = c.getLong(c.getColumnIndexOrThrow(android.app.DownloadManager.COLUMN_BYTES_DOWNLOADED_SO_FAR))
                                out["total"] = c.getLong(c.getColumnIndexOrThrow(android.app.DownloadManager.COLUMN_TOTAL_SIZE_BYTES))
                                out["reason"] = c.getInt(c.getColumnIndexOrThrow(android.app.DownloadManager.COLUMN_REASON))
                                val uri = c.getString(c.getColumnIndexOrThrow(android.app.DownloadManager.COLUMN_LOCAL_URI)) ?: ""
                                out["path"] = if (uri.startsWith("file://")) android.net.Uri.parse(uri).path ?: "" else ""
                            }
                        }
                        result.success(out); return@setMethodCallHandler
                    }
                    // Purane update downloads (jaise 1.6.2) Download Manager se hatao, warna net aate hi khud chal parte hain
                    "sysdlCleanup" -> {
                        val cur = (call.argument<String>("cur") ?: "0").split(".").map { it.toIntOrNull() ?: 0 }
                        fun newer(v: String): Boolean {
                            val a = v.split(".").map { it.toIntOrNull() ?: 0 }
                            for (i in 0 until maxOf(a.size, cur.size)) {
                                val x = a.getOrElse(i) { 0 }; val y = cur.getOrElse(i) { 0 }
                                if (x != y) return x > y
                            }
                            return false
                        }
                        var n = 0
                        try {
                            val dm = app.getSystemService(DOWNLOAD_SERVICE) as android.app.DownloadManager
                            val rx = Regex("^NexGrab (\\S+) update$")
                            val ids = ArrayList<Long>()
                            dm.query(android.app.DownloadManager.Query())?.use { c ->
                                while (c.moveToNext()) {
                                    val t = c.getString(c.getColumnIndexOrThrow(android.app.DownloadManager.COLUMN_TITLE)) ?: ""
                                    val m = rx.find(t) ?: continue
                                    if (!newer(m.groupValues[1])) ids.add(c.getLong(c.getColumnIndexOrThrow(android.app.DownloadManager.COLUMN_ID)))
                                }
                            }
                            if (ids.isNotEmpty()) n += dm.remove(*ids.toLongArray())
                        } catch (_: Throwable) {}
                        try {
                            app.getExternalFilesDir(android.os.Environment.DIRECTORY_DOWNLOADS)?.listFiles()?.forEach { f ->
                                val m = Regex("^NexGrab-(.+)\\.apk$").find(f.name) ?: return@forEach
                                if (!newer(m.groupValues[1]) && f.delete()) n++
                            }
                        } catch (_: Throwable) {}
                        result.success(n); return@setMethodCallHandler
                    }
                    // App browser ki har WebView: site jo bhi file de (bina .zip waghera wale link bhi) -> NexGrab
                    "hookDownloads" -> {
                        try { host?.get()?.let { a -> a.hookWebViews(a.window.decorView) } } catch (_: Throwable) {}
                        result.success(true); return@setMethodCallHandler
                    }
                    "flushCookies" -> {
                        try { android.webkit.CookieManager.getInstance().flush() } catch (_: Throwable) {}
                        result.success(true); return@setMethodCallHandler
                    }
                    "sysdlCancel" -> {
                        val dm = app.getSystemService(DOWNLOAD_SERVICE) as android.app.DownloadManager
                        dm.remove((call.argument<Number>("id") ?: 0).toLong())
                    }
                    // Account hatao: us site ki saari cookies khatam
                    "clearCookies" -> {
                        try {
                            val url = call.argument<String>("url")!!
                            val cm = android.webkit.CookieManager.getInstance()
                            val host = android.net.Uri.parse(url).host ?: ""
                            val base = host.removePrefix("www.").removePrefix("m.")
                            (cm.getCookie(url) ?: "").split(";").map { it.trim().substringBefore("=") }.filter { it.isNotEmpty() }.forEach { n ->
                                for (d in listOf(host, ".$base", base)) {
                                    cm.setCookie("https://$d/", "$n=; Max-Age=0; Path=/; Domain=$d")
                                    cm.setCookie("https://$d/", "$n=; Max-Age=0; Path=/")
                                }
                            }
                            cm.flush()
                        } catch (_: Throwable) {}
                    }
                    // Browser ki cookies (login wali Instagram waghera)
                    "cookies" -> {
                        val c = try { android.webkit.CookieManager.getInstance().getCookie(call.argument<String>("url")) ?: "" } catch (_: Throwable) { "" }
                        result.success(c); return@setMethodCallHandler
                    }
                    // Gallery / WhatsApp ko nayi file batao
                    "scan" -> {
                        val path = call.argument<String>("path")
                        if (path != null) MediaScannerConnection.scanFile(applicationContext, arrayOf(path), null, null)
                    }
                }
                result.success(true)
            } catch (e: Throwable) {
                result.success(false)
            }
        }
    }

    private fun setWebProxy(on: Boolean, result: MethodChannel.Result) {
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE)) {
            result.success(false); return
        }
        val exec = ContextCompat.getMainExecutor(applicationContext)
        try {
            if (on) {
                // Pehle HTTP tunnel (har WebView par chalta hai, https sites ke liye),
                // .onion / http sites ke liye SOCKS5 bhi rule mein (jahan support ho).
                val cfg = try {
                    ProxyConfig.Builder()
                        .addProxyRule("socks5://127.0.0.1:${TorBridge.SOCKS}")
                        .apply { listOf("*.instagram.com", "instagram.com", "*.cdninstagram.com", "*.facebook.com", "facebook.com",
                            "*.fbcdn.net", "*.threads.net", "accounts.google.com", "*.gstatic.com").forEach { addBypassRule(it) } }
                        .build()
                } catch (e: Throwable) {
                    ProxyConfig.Builder().addProxyRule("http://127.0.0.1:${TorBridge.HTTP}")
                        .apply { listOf("*.instagram.com", "instagram.com", "*.cdninstagram.com", "*.facebook.com", "facebook.com",
                            "*.fbcdn.net", "*.threads.net", "accounts.google.com", "*.gstatic.com").forEach { addBypassRule(it) } }.build()
                }
                try {
                    ProxyController.getInstance().setProxyOverride(cfg, exec) { result.success(true) }
                } catch (e: Throwable) {
                    CrashLog.write(applicationContext, "WebView socks proxy", e)
                    val http = ProxyConfig.Builder().addProxyRule("http://127.0.0.1:${TorBridge.HTTP}").build()
                    ProxyController.getInstance().setProxyOverride(http, exec) { result.success(true) }
                }
            } else {
                ProxyController.getInstance().clearProxyOverride(exec) { result.success(true) }
            }
        } catch (e: Throwable) {
            result.success(false)
        }
    }

    private val hooked = java.util.WeakHashMap<android.webkit.WebView, Boolean>()

    private fun hookWebViews(v: android.view.View?) {
        when (v) {
            is android.webkit.WebView -> if (hooked[v] != true) {
                hooked[v] = true
                v.setDownloadListener { url, ua, cd, mime, len ->
                    val name = try { android.webkit.URLUtil.guessFileName(url, cd, mime) } catch (_: Throwable) { "" }
                    val cookie = try { android.webkit.CookieManager.getInstance().getCookie(url) ?: "" } catch (_: Throwable) { "" }
                    bgCh?.invokeMethod("webDownload", mapOf(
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
        host = java.lang.ref.WeakReference(this)
        super.onCreate(savedInstanceState)
        readIntent(intent)
    }

    override fun onNewIntent(intent: Intent) {
        super.onNewIntent(intent)
        readIntent(intent)
        val text = sharedText
        if (text != null) {
            shareChannel?.invokeMethod("shared", text)
            sharedText = null
        }
    }

    private fun readIntent(i: Intent?) {
        if (i == null) return
        if (i.action == Intent.ACTION_SEND && (i.type ?: "").startsWith("text/")) {
            sharedText = i.getStringExtra(Intent.EXTRA_TEXT)
        }
    }
}
