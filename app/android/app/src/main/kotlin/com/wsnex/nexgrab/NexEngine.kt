package com.wsnex.nexgrab

import android.content.Context
import android.content.Intent
import android.media.MediaScannerConnection
import android.net.Uri
import android.os.Build
import android.os.PowerManager
import android.provider.Settings
import androidx.core.content.ContextCompat
import androidx.webkit.ProxyConfig
import androidx.webkit.ProxyController
import androidx.webkit.WebViewFeature
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.embedding.engine.FlutterEngineCache
import io.flutter.embedding.engine.dart.DartExecutor
import io.flutter.plugin.common.MethodChannel

/**
 * App ka engine (Dart) aur us ke native kaam - screen (activity) ke baghair bhi chalte hain.
 * Phone app ko maar de to Android service dobara chalata hai, service yahan se engine uthati hai aur
 * adhoore downloads khud wahin se chal parte hain.
 */
object NexEngine {
    private const val ENGINE = "nexgrab_main"
    @Volatile private var ytBridge: YtDlpBridge? = null
    @Volatile private var torBridge: TorBridge? = null
    @Volatile var bgCh: MethodChannel? = null
    @Volatile var shareChannel: MethodChannel? = null
    @Volatile var visible = false // app ki screen saamne hai
    @Volatile var sharedText: String? = null
    @Volatile private var dartReady = false

    /** Share se aaya link: Dart pehle se chal raha ho to foran do, warna wo shuru hote hi khud maang lega */
    fun giveShared() {
        val t = sharedText ?: return
        if (!dartReady) return
        sharedText = null
        shareChannel?.invokeMethod("shared", t)
    }
    @Volatile var host: java.lang.ref.WeakReference<MainActivity>? = null

    fun ensure(context: Context): FlutterEngine {
        FlutterEngineCache.getInstance().get(ENGINE)?.let { return it }
        val app = context.applicationContext
        val e = FlutterEngine(app)
        io.flutter.plugins.GeneratedPluginRegistrant.registerWith(e)
        wire(app, e)
        FlutterEngineCache.getInstance().put(ENGINE, e)
        e.dartExecutor.executeDartEntrypoint(DartExecutor.DartEntrypoint.createDefault())
        return e
    }

    private fun wire(app: Context, e: FlutterEngine) {
        val messenger = e.dartExecutor.binaryMessenger
        CrashLog.install(app)
        MethodChannel(messenger, "nexgrab/crash").setMethodCallHandler { call, result ->
            if (call.method == "take") result.success(CrashLog.take(app)) else result.notImplemented()
        }

        // Share -> NexGrab
        shareChannel = MethodChannel(messenger, "nexgrab/share").also { ch ->
            ch.setMethodCallHandler { call, result ->
                when (call.method) {
                    "getShared" -> { dartReady = true; result.success(sharedText); sharedText = null }
                    else -> result.notImplemented()
                }
            }
        }

        // Built-in Tor + browser proxy
        val torCh = MethodChannel(messenger, "nexgrab/tor")
        val bridge = torBridge ?: TorBridge(app, torCh).also { torBridge = it }
        torCh.setMethodCallHandler { call, result ->
            when (call.method) {
                "start" -> { bridge.start(); result.success(bridge.status()) }
                "stop" -> { bridge.stop(); result.success(bridge.status()) }
                "status" -> result.success(bridge.status())
                "webProxy" -> setWebProxy(app, call.argument<Boolean>("on") == true, result)
                else -> result.notImplemented()
            }
        }

        // Phone ke andar yt-dlp
        val ytCh = MethodChannel(messenger, "nexgrab/ytdlp")
        val yt = ytBridge ?: YtDlpBridge(app, ytCh).also { ytBridge = it }
        ytCh.setMethodCallHandler { call, result -> yt.handle(call, result) }

        // Background downloads
        bgCh = MethodChannel(messenger, "nexgrab/bg")
        bgCh!!.setMethodCallHandler { call, result ->
            try {
                val i = Intent(app, KeepAliveService::class.java)
                when (call.method) {
                    "start" -> {
                        i.putExtra("text", call.argument<String>("text") ?: "Downloads chal rahe hain")
                        i.putExtra("title", call.argument<String>("title") ?: "NexGrab")
                        i.putExtra("progress", call.argument<Int>("progress") ?: -1)
                        // Service chal rahi ho to sirf notification badlo: background se baar baar "start" Android 12+ rok deta hai
                        if (!KeepAliveService.refresh(i)) {
                            if (Build.VERSION.SDK_INT >= 26) app.startForegroundService(i) else app.startService(i)
                        }
                    }
                    "stop" -> app.stopService(i)
                    // Peeche speed girne ki phone wali wajahein
                    "bgState" -> {
                        val pm = app.getSystemService(Context.POWER_SERVICE) as PowerManager
                        val am = app.getSystemService(Context.ACTIVITY_SERVICE) as android.app.ActivityManager
                        val cm = app.getSystemService(Context.CONNECTIVITY_SERVICE) as android.net.ConnectivityManager
                        val caps = cm.getNetworkCapabilities(cm.activeNetwork)
                        result.success(mapOf(
                            "sdk" to Build.VERSION.SDK_INT, "model" to "${Build.MANUFACTURER} ${Build.MODEL}",
                            "battery" to pm.isIgnoringBatteryOptimizations(app.packageName),
                            "restricted" to (Build.VERSION.SDK_INT >= 28 && am.isBackgroundRestricted),
                            "saver" to pm.isPowerSaveMode,
                            "data" to (cm.restrictBackgroundStatus == android.net.ConnectivityManager.RESTRICT_BACKGROUND_STATUS_ENABLED),
                            "wifi" to (caps?.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI) == true)))
                        return@setMethodCallHandler
                    }
                    // Is folder wali storage mein khaali jagah (bytes)
                    "free" -> {
                        result.success(android.os.StatFs(call.argument<String>("path")!!).availableBytes); return@setMethodCallHandler
                    }
                    "openFolder" -> {
                        result.success(Places.open(host?.get() ?: app, call.argument<String>("path")!!)); return@setMethodCallHandler
                    }
                    // Pichli install ki files: Android nayi install ko nahi dikhata, user folder ki ijazat de to dikhti hain
                    "oldList" -> {
                        val a = host?.get()
                        if (OldFiles.tree(app) != null || a == null || call.argument<Boolean>("ask") != true) result.success(OldFiles.list(app)) else a.pickOldFolder(result)
                        return@setMethodCallHandler
                    }
                    "oldDelete" -> {
                        result.success(OldFiles.delete(app, call.argument<List<String>>("uris") ?: emptyList())); return@setMethodCallHandler
                    }
                    // Xiaomi waghera background mein band na karein
                    "battery" -> {
                        val pm = app.getSystemService(Context.POWER_SERVICE) as PowerManager
                        if (Build.VERSION.SDK_INT >= 23 && !pm.isIgnoringBatteryOptimizations(app.packageName)) {
                            try {
                                val a = host?.get()
                                val bi = Intent(Settings.ACTION_REQUEST_IGNORE_BATTERY_OPTIMIZATIONS, Uri.parse("package:${app.packageName}"))
                                a?.startActivity(bi) // screen khuli ho tab hi poocho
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
                        val dm = app.getSystemService(Context.DOWNLOAD_SERVICE) as android.app.DownloadManager
                        result.success(dm.enqueue(req)); return@setMethodCallHandler
                    }
                    "sysdlStatus" -> {
                        val dm = app.getSystemService(Context.DOWNLOAD_SERVICE) as android.app.DownloadManager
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
                            val dm = app.getSystemService(Context.DOWNLOAD_SERVICE) as android.app.DownloadManager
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
                        val dm = app.getSystemService(Context.DOWNLOAD_SERVICE) as android.app.DownloadManager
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
                    // RAR / 7z: list aur nikalna, alag thread par
                    "arcList", "arcExtract" -> {
                        val p = call.argument<String>("path")!!
                        val main = android.os.Handler(android.os.Looper.getMainLooper())
                        Thread {
                            try {
                                val r: Any = if (call.method == "arcList") Archives.list(p) else {
                                    Archives.extract(p, call.argument<String>("name")!!, call.argument<String>("out")!!); true
                                }
                                main.post { result.success(r) }
                            } catch (e: Throwable) {
                                main.post { result.error("arc", e.message ?: "$e", null) }
                            }
                        }.start()
                        return@setMethodCallHandler
                    }
                    "screen" -> {
                        val am = app.getSystemService(Context.AUDIO_SERVICE) as android.media.AudioManager
                        val s = android.media.AudioManager.STREAM_MUSIC
                        val w = host?.get()?.window?.attributes?.screenBrightness ?: -1f
                        val b = if (w >= 0) w.toDouble() else android.provider.Settings.System.getInt(app.contentResolver, "screen_brightness", 128) / 255.0
                        result.success(mapOf("vol" to am.getStreamVolume(s).toDouble() / am.getStreamMaxVolume(s), "bright" to b.coerceIn(0.0, 1.0)))
                        return@setMethodCallHandler
                    }
                    "setVol" -> {
                        val am = app.getSystemService(Context.AUDIO_SERVICE) as android.media.AudioManager
                        val s = android.media.AudioManager.STREAM_MUSIC
                        am.setStreamVolume(s, Math.round(call.argument<Double>("v")!! * am.getStreamMaxVolume(s)).toInt(), 0)
                    }
                    "setBright" -> host?.get()?.let { a ->
                        a.window.attributes = a.window.attributes.also {
                            val v = call.argument<Double>("v")!!.toFloat()
                            it.screenBrightness = if (v < 0) -1f else v.coerceIn(0.01f, 1f)
                        }
                    }
                    "arcStop" -> Archives.stop = true
                    // Gallery / WhatsApp ko nayi file batao
                    "scan" -> {
                        val path = call.argument<String>("path")
                        if (path != null) MediaScannerConnection.scanFile(app, arrayOf(path), null, null)
                    }
                }
                result.success(true)
            } catch (e: Throwable) {
                result.success(false)
            }
        }
    }

    private fun setWebProxy(app: Context, on: Boolean, result: MethodChannel.Result) {
        if (!WebViewFeature.isFeatureSupported(WebViewFeature.PROXY_OVERRIDE)) {
            result.success(false); return
        }
        val exec = ContextCompat.getMainExecutor(app)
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
                    CrashLog.write(app, "WebView socks proxy", e)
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
}
