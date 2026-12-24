package com.wsnex.nexgrab

import android.content.Context
import android.media.MediaExtractor
import android.media.MediaFormat
import android.net.Uri
import android.os.Handler
import android.os.Looper
import androidx.media3.common.MediaItem
import androidx.media3.common.MimeTypes
import androidx.media3.transformer.Composition
import androidx.media3.transformer.ExportException
import androidx.media3.transformer.ExportResult
import androidx.media3.transformer.ProgressHolder
import androidx.media3.transformer.Transformer
import com.yausername.aria2c.Aria2c
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import com.yausername.youtubedl_android.YoutubeDLResponse
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors

/** Phone ke andar yt-dlp + ffmpeg. Server ke baghair 1000+ sites. */
class YtDlpBridge(private val ctx: Context, private val channel: MethodChannel) {
    @Volatile private var ready = false
    @Volatile private var aria = false
    // YouTube paheli phone ke Chrome engine (WebView) mein: "port;key" app ke local server ka (JscWeb.dart)
    @Volatile private var jsc: String? = null
    @Volatile private var pluginDir: File? = null

    /// yt-dlp plugin (assets/ytplugins) files folder mein - har dafa app chalne par taaza copy
    private fun plugins(): File? {
        pluginDir?.let { return it }
        return try {
            val rel = "ytplugins/nexgrab/yt_dlp_plugins/extractor/nexgrab_jsc.py"
            val out = File(ctx.filesDir, rel)
            out.parentFile?.mkdirs()
            ctx.assets.open(rel).use { i -> out.outputStream().use { o -> i.copyTo(o) } }
            File(ctx.filesDir, "ytplugins").also { pluginDir = it }
        } catch (e: Throwable) {
            null
        }
    }
    private val main = Handler(Looper.getMainLooper())
    private val pool = Executors.newCachedThreadPool()

    private val ytDir get() = File(File(ctx.noBackupFilesDir, YoutubeDL.baseName), YoutubeDL.ytdlpDirName)

    /** Purani yt-dlp file hata do - library sirf tab nayi lagati hai jab file na ho */
    private fun resetYtdlp() {
        try { ytDir.deleteRecursively() } catch (_: Throwable) {}
        ctx.getSharedPreferences("youtubedl-android", Context.MODE_PRIVATE).edit()
            .remove("dlpVersion").remove("dlpVersionName").apply()
    }

    private fun appVer(): Long = try {
        val pi = ctx.packageManager.getPackageInfo(ctx.packageName, 0)
        if (android.os.Build.VERSION.SDK_INT >= 28) pi.longVersionCode else @Suppress("DEPRECATION") pi.versionCode.toLong()
    } catch (_: Throwable) { 0L }

    /** Chalti yt-dlp ki file kabhi na badlo: download = read lock, file badalna = write lock */
    private val lock = java.util.concurrent.locks.ReentrantReadWriteLock()

    private fun sha256(f: File): String {
        val md = java.security.MessageDigest.getInstance("SHA-256")
        f.inputStream().use { i -> val b = ByteArray(1 shl 16); while (true) { val n = i.read(b); if (n < 0) break; md.update(b, 0, n) } }
        return md.digest().joinToString("") { "%02x".format(it) }
    }

    private fun http(url: String, follow: Boolean = true): java.net.HttpURLConnection =
        (java.net.URL(url).openConnection() as java.net.HttpURLConnection).apply {
            connectTimeout = 15000; readTimeout = 30000; instanceFollowRedirects = follow
            setRequestProperty("User-Agent", "NexGrab")
        }

    private val prefs get() = ctx.getSharedPreferences("nexgrab_ytdlp", Context.MODE_PRIVATE)
    private val libPrefs get() = ctx.getSharedPreferences("youtubedl-android", Context.MODE_PRIVATE)
    /** library ke saath aane wali yt-dlp (youtubedl-android 0.18.1) */
    private val libBundled = "2025.11.12"

    fun currentVersion(): String = libPrefs.getString("dlpVersion", null) ?: libBundled

    /** yt-dlp file badlo - sirf tab jab koi download na chal raha ho (chalti file badalne se ZipImportError) */
    private fun swapIn(src: File, tag: String, wait: Boolean): Boolean {
        var got = false
        val tries = if (wait) 180 else 1
        for (k in 0 until tries) {
            if (lock.writeLock().tryLock()) { got = true; break }
            if (wait) Thread.sleep(20000)
        }
        if (!got) return false
        try {
            ytDir.mkdirs()
            val cur = File(ytDir, YoutubeDL.ytdlpBin)
            if (!src.renameTo(cur)) { src.copyTo(cur, overwrite = true); src.delete() }
            if (tag.isNotEmpty()) libPrefs.edit().putString("dlpVersion", tag).putString("dlpVersionName", "yt-dlp $tag").apply()
        } finally { lock.writeLock().unlock() }
        return true
    }

    /** APK ke andar build ke waqt ki sab se nayi yt-dlp - net ke baghair, phone par purani ho to laga do */
    private fun installBundled() {
        try {
            val tag = ctx.assets.open("ytdlp/version.txt").bufferedReader().readText().trim()
            if (tag.isEmpty() || tag <= currentVersion()) return
            val tmp = File(ctx.cacheDir, "yt-dlp.asset")
            ctx.assets.open("ytdlp/yt-dlp").use { i -> tmp.outputStream().use { o -> i.copyTo(o, 1 shl 16) } }
            if (tmp.length() < 1_000_000) { tmp.delete(); return }
            swapIn(tmp, tag, wait = false)
        } catch (e: Throwable) { CrashLog.write(ctx, "yt-dlp bundled", e) }
    }

    /**
     * GitHub se nayi yt-dlp (YouTube har kuch hafte badalta hai). Alag file mein poori download, SHA-256 check,
     * phir sirf tab lagao jab koi download na chal raha ho. Wapas: ek line ka nateeja.
     */
    private val updating = java.util.concurrent.atomic.AtomicBoolean(false)

    private fun doUpdate(wait: Boolean): String {
        if (!updating.compareAndSet(false, true)) return "Update pehle se chal raha hai, thori der baad dekhein"
        try { return doUpdateInner(wait) } finally { updating.set(false) }
    }

    private fun doUpdateInner(wait: Boolean): String {
        val tmp = File(ctx.cacheDir, "yt-dlp.new")
        try {
            val base = "https://github.com/yt-dlp/yt-dlp/releases/latest/download/"
            val want = http(base + "SHA2-256SUMS").inputStream.bufferedReader().readLines()
                .firstOrNull { it.trim().endsWith("  yt-dlp") }?.trim()?.substringBefore(" ")?.lowercase()
                ?: return "GitHub se jawab nahi mila"
            val cur = File(ytDir, YoutubeDL.ytdlpBin)
            if (cur.isFile && sha256(cur) == want) {
                prefs.edit().putLong("lastUpdate", System.currentTimeMillis()).apply()
                return "Pehle se latest hai (${currentVersion()})"
            }
            val tag = try {
                // .../releases/download/<tag>/yt-dlp
                http(base + "yt-dlp", follow = false).getHeaderField("Location")?.substringBeforeLast("/")?.substringAfterLast("/")
            } catch (_: Throwable) { null } ?: ""
            tmp.delete()
            http(base + "yt-dlp").inputStream.use { i -> tmp.outputStream().use { o -> i.copyTo(o, 1 shl 16) } }
            if (sha256(tmp) != want) { tmp.delete(); return "Download adhoora aaya, dobara try karein" }
            if (!swapIn(tmp, tag, wait)) { tmp.delete(); return "Abhi download chal raha hai - khatam hone ke baad dobara dabayein" }
            prefs.edit().putLong("lastUpdate", System.currentTimeMillis()).apply()
            return "Update ho gaya: ${tag.ifEmpty { "latest" }}"
        } catch (e: Throwable) {
            tmp.delete()
            return "Update nahi hua (net / GitHub nahi khula): ${e.message ?: e.javaClass.simpleName}".take(160)
        }
    }

    /** Purani app jaisa: app khulte hi, 2 din baad, background mein */
    private fun autoUpdate(force: Boolean = false) {
        val last = prefs.getLong("lastUpdate", 0L)
        if (!force && System.currentTimeMillis() - last < 2L * 24 * 3600 * 1000) return
        pool.execute { doUpdate(wait = true) }
    }

    private fun broken(e: Throwable): Boolean {
        val m = (e.message ?: "") + " " + (e.cause?.message ?: "")
        return m.contains("no such option") || m.contains("ZipImportError") || m.contains("bad local file header") ||
            m.contains("can't open file")
    }

    private fun runYt(r: YoutubeDLRequest, id: String?, cb: ((Float, Long, String) -> Unit)?): YoutubeDLResponse {
        lock.readLock().lock()
        try { return YoutubeDL.getInstance().execute(r, id, cb) } finally { lock.readLock().unlock() }
    }

    /** execute + agar yt-dlp file purani/kharab ho to app wali sahi file laga kar dobara */
    private fun exec(r: YoutubeDLRequest, id: String? = null, cb: ((Float, Long, String) -> Unit)? = null): YoutubeDLResponse =
        try {
            runYt(r, id, cb)
        } catch (e: Throwable) {
            if (broken(e)) {
                val w = lock.writeLock()
                // Line mein khare ho kar intezar mat karo (warna baaqi saare downloads 0% par ruk jate hain):
                // har 2 sec koshish, 2 minute tak
                var got = false
                for (k in 0 until 60) { if (w.tryLock()) { got = true; break }; Thread.sleep(2000) }
                try {
                    resetYtdlp()
                    YoutubeDL.getInstance().init_ytdlp(ctx, ytDir)
                } finally { if (got) w.unlock() }
                installBundled()
                ctx.getSharedPreferences("nexgrab_ytdlp", Context.MODE_PRIVATE).edit().putLong("lastUpdate", 0L).apply()
                autoUpdate(force = true)
                runYt(r, id, cb)
            } else throw e
        }

    private fun ensure() {
        if (ready) return
        synchronized(this) {
            if (!ready) {
                val p = ctx.getSharedPreferences("nexgrab_ytdlp", Context.MODE_PRIVATE)
                val v = appVer()
                if (p.getLong("appVer", -1L) != v) {
                    // App update hui: pichle version ki yt-dlp hata kar is version wali lagao
                    resetYtdlp()
                    p.edit().putLong("appVer", v).putLong("lastUpdate", 0L).apply()
                }
                YoutubeDL.getInstance().init(ctx)
                try { FFmpeg.getInstance().init(ctx) } catch (e: Throwable) { CrashLog.write(ctx, "ffmpeg init", e) }
                try { Aria2c.getInstance().init(ctx); aria = true } catch (e: Throwable) { CrashLog.write(ctx, "aria2c init", e) }
                installBundled()
                ready = true
                autoUpdate()
            }
        }
    }

    private fun clean(e: Throwable): String {
        val m = (e.message ?: e.toString()).lines().filter { it.contains("ERROR") }.lastOrNull()
            ?: (e.message ?: e.toString()).lines().lastOrNull { it.isNotBlank() } ?: e.toString()
        return m.replace("ERROR: ", "").replace(Regex("\\u001B\\[[0-9;]*m"), "").take(400)
    }

    /** App ke Browser mein login ho to wohi cookies yt-dlp ko (Instagram, FB waghera). */
    private fun cookieFile(url: String): File? = try {
        val host = android.net.Uri.parse(url).host ?: ""
        // Instagram: account ki hifazat - login wala kaam sirf app ka apna browser-jaisa raasta karta hai
        if (host.contains("instagram.com")) return null
        // X / Twitter: kabhi account nahi (public posts bina login chalti hain; app ki requests se account ban hota tha)
        if (host == "x.com" || host.endsWith(".x.com") || host.contains("twitter.com") || host.contains("twimg.com")) return null
        val raw = android.webkit.CookieManager.getInstance().getCookie(url) ?: ""
        if (host.isEmpty() || raw.isBlank()) null else {
            val dom = "." + host.removePrefix("www.").removePrefix("m.")
            val sb = StringBuilder("# Netscape HTTP Cookie File\n")
            raw.split(";").map { it.trim() }.filter { it.contains("=") }.forEach {
                val i = it.indexOf('=')
                sb.append("$dom\tTRUE\t/\tTRUE\t2000000000\t${it.substring(0, i)}\t${it.substring(i + 1)}\n")
            }
            File(ctx.cacheDir, "ck_${host.hashCode()}.txt").apply { writeText(sb.toString()) }
        }
    } catch (_: Throwable) { null }

    private fun base(r: YoutubeDLRequest, proxy: String?, url: String = "", alt: Boolean = false, dl: Boolean = false) {
        // YouTube: dono settings EK hi --extractor-args mein (do dafa doge to doosra pehle ko mita deta hai)
        val yt = Regex("youtube\\.com|youtu\\.be").containsMatchIn(url)
        // YouTube pehli koshish: "visionos" client - JavaScript challenge nahi (phone par 1-3 min bachte hain),
        // PO token nahi, account cookies nahi (cookies se yt-dlp sirf challenge wale clients chalata hai).
        // Na chale (403 / login / 18+) to doosri koshish: yt-dlp ke apne default clients + account.
        if (yt && !alt) r.addOption("--extractor-args", "youtube:player_client=visionos")
        // Paheli (JS challenge) pehle phone ke Chrome engine (tez) se; na chale to yt-dlp khud QuickJS (purana tareeqa)
        val j = jsc
        if (yt && j != null && j.contains(';')) plugins()?.let { d ->
            r.addOption("--plugin-dirs", d.absolutePath)
            val (port, key) = j.split(';', limit = 2)
            r.addOption("--extractor-args", "nexgrabjsc:port=$port;key=$key")
        }
        // Har site: pehli koshish BILKUL bina login. Account sirf doosri koshish mein, jab site ne khud kaha ke
        // video private / login wali hai (Dart _retry). Public video par aap ka account kabhi istemal nahi hota.
        if (url.isNotEmpty() && alt) cookieFile(url)?.let { r.addOption("--cookies", it.absolutePath) }
        r.addOption("--no-playlist")
        r.addOption("--no-warnings")
        r.addOption("--no-check-certificates")
        r.addOption("--geo-bypass")
        if (!proxy.isNullOrBlank()) {
            r.addOption("--proxy", proxy)
            r.addOption("--socket-timeout", "90")
            r.addOption("--retries", "15")
            r.addOption("--fragment-retries", "40")
            r.addOption("--retry-sleep", "3")
            // Tor par koi hissa na aaye to chupke se adhoori file na bane - saaf error, phir naye raaste se
            r.addOption("--abort-on-unavailable-fragments")
        } else {
            r.addOption("--socket-timeout", "40")
            r.addOption("--retries", "5")
            r.addOption("--fragment-retries", "15")
        }
    }

    /** Video H.264 + AAC (MP4) nahi hai to true. */
    private fun needsConvert(f: File): Boolean {
        val ex = MediaExtractor()
        return try {
            ex.setDataSource(f.absolutePath)
            var v: String? = null
            var a: String? = null
            for (i in 0 until ex.trackCount) {
                val m = ex.getTrackFormat(i).getString(MediaFormat.KEY_MIME) ?: continue
                if (m.startsWith("video/") && v == null) v = m
                if (m.startsWith("audio/") && a == null) a = m
            }
            if (v == null) return false
            v != MimeTypes.VIDEO_H264 ||
                (a != null && a != MimeTypes.AUDIO_AAC && a != MimeTypes.AUDIO_MPEG) ||
                !f.name.endsWith(".mp4", ignoreCase = true)
        } catch (e: Throwable) {
            false
        } finally {
            try { ex.release() } catch (_: Throwable) {}
        }
    }

    /** Phone ke hardware encoder se H.264 + AAC MP4. */
    private fun convert(id: String, input: File): File {
        val tmp = File(input.parentFile, input.nameWithoutExtension + ".nxh264.mp4")
        val latch = CountDownLatch(1)
        var err: Throwable? = null
        main.post {
            try {
                val t = Transformer.Builder(ctx)
                    .setVideoMimeType(MimeTypes.VIDEO_H264)
                    .setAudioMimeType(MimeTypes.AUDIO_AAC)
                    .addListener(object : Transformer.Listener {
                        override fun onCompleted(composition: Composition, exportResult: ExportResult) {
                            latch.countDown()
                        }

                        override fun onError(composition: Composition, exportResult: ExportResult, exportException: ExportException) {
                            err = exportException
                            latch.countDown()
                        }
                    })
                    .build()
                t.start(MediaItem.fromUri(Uri.fromFile(input)), tmp.absolutePath)
                val holder = ProgressHolder()
                val t0 = System.currentTimeMillis()
                var lastP = 0.0
                val poll = object : Runnable {
                    override fun run() {
                        if (latch.count == 0L) return
                        // Kuch videos par phone ka encoder atak jata hai: 20 minute ke baad chhor do, asli file de do
                        if (System.currentTimeMillis() - t0 > 20 * 60 * 1000L) {
                            try { t.cancel() } catch (_: Throwable) {}
                            err = RuntimeException("H.264 convert bahut lamba - asli file")
                            latch.countDown()
                            return
                        }
                        try {
                            if (t.getProgress(holder) == Transformer.PROGRESS_STATE_AVAILABLE) lastP = holder.progress.toDouble()
                            // Har dafa batao (progress na bhi mile) - taake app samjhe kaam chal raha hai, atka nahi
                            channel.invokeMethod("progress", mapOf("id" to id, "p" to lastP, "eta" to -1L, "stage" to "convert"))
                        } catch (_: Throwable) {}
                        main.postDelayed(this, 500)
                    }
                }
                main.postDelayed(poll, 500)
            } catch (e: Throwable) {
                err = e
                latch.countDown()
            }
        }
        latch.await()
        err?.let { tmp.delete(); throw it }
        input.delete()
        val fin = File(input.parentFile, input.nameWithoutExtension + ".mp4")
        if (!tmp.renameTo(fin)) return tmp
        return fin
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "info" -> pool.execute {
                try {
                    ensure()
                    call.argument<String>("jsc")?.let { jsc = it }
                    val r = YoutubeDLRequest(call.argument<String>("url")!!)
                    base(r, call.argument<String>("proxy"), call.argument<String>("url")!!, call.argument<Boolean>("alt") == true)
                    // Poori playlist / mix: sirf naam aur link (halki request)
                    val list = call.argument<Int>("list") ?: 0
                    if (list > 0) {
                        r.addOption("--yes-playlist")
                        r.addOption("--flat-playlist")
                        r.addOption("--playlist-end", list.toString())
                    }
                    r.addOption("-J")
                    val resp = exec(r)
                    main.post { result.success(resp.out) }
                } catch (e: Throwable) {
                    val msg = clean(e)
                    main.post { result.error("ytdlp", msg, null) }
                }
            }
            "download" -> pool.execute {
                val id = call.argument<String>("id")!!
                try {
                    ensure()
                    call.argument<String>("jsc")?.let { jsc = it }
                    val q = call.argument<String>("q") ?: "best"
                    // Purani adhoori file rehne do - yt-dlp wahin se aage chalata hai (resume)
                    val dir = File(ctx.cacheDir, "ytdlp/$id").apply { mkdirs() }
                    // Grab ki maloomat mili ho to site dobara nahi kholte (YouTube ka JS challenge dobara nahi) - foran download
                    val info = call.argument<String>("info")
                    val r = if (!info.isNullOrEmpty()) {
                        val f = File(dir, "info.json"); f.writeText(info)
                        YoutubeDLRequest(emptyList<String>()).apply { addOption("--load-info-json", f.absolutePath) }
                    } else YoutubeDLRequest(call.argument<String>("url")!!)
                    base(r, call.argument<String>("proxy"), call.argument<String>("url")!!, call.argument<Boolean>("alt") == true, dl = true)
                    call.argument<String>("referer")?.takeIf { it.startsWith("http") }?.let { r.addOption("--referer", it) }
                    r.addOption("-o", dir.absolutePath + "/%(title).80B.%(ext)s")
                    r.addOption("--restrict-filenames")
                    r.addOption("--no-mtime")
                    r.addOption("--concurrent-fragments", if (call.argument<String>("proxy").isNullOrBlank()) "8" else "4")
                    r.addOption("--newline")
                    r.addOption("--continue")
                    // aria2c band: us ke saath yt-dlp koi % nahi bhejta (0% par atka dikhta tha) aur YouTube 16 connections par
                    // raftaar gira deta / 403 deta hai. yt-dlp ka apna downloader tukre ek saath (--concurrent-fragments) laata hai.
                    if (q == "audio") {
                        r.addOption("-f", "ba/b")
                        r.addOption("-x")
                        r.addOption("--audio-format", "mp3")
                        r.addOption("--audio-quality", "192K")
                    } else {
                        val cap = if (q.all { it.isDigit() }) "[height<=$q]" else ""
                        // Codec: H.264 + AAC pehle (har phone / WhatsApp par chalta hai)
                        r.addOption("-f", "bv*${cap}[vcodec^=avc1]+ba[acodec^=mp4a]/bv*${cap}+ba/b${cap}/b")
                        r.addOption("-S", "vcodec:h264,res,acodec:aac")
                        r.addOption("--merge-output-format", "mp4")
                    }
                    val resp = exec(r, id) { progress, eta, line ->
                        main.post {
                            try { channel.invokeMethod("progress", mapOf("id" to id, "p" to progress.toDouble(), "eta" to eta, "line" to (line ?: ""))) } catch (_: Throwable) {}
                        }
                    }
                    val file = dir.walkTopDown().filter {
                        it.isFile && it.length() > 0 && !it.name.contains(".part") && !it.name.endsWith(".ytdl") &&
                            !it.name.endsWith(".txt") && !it.name.endsWith(".json")
                    }.maxByOrNull { it.length() }
                    if (file == null) {
                        // Agli koshish bilkul naye sire se
                        dir.deleteRecursively()
                        val log = (resp.err + "\n" + resp.out).lines().map { it.trim() }
                            .filter { it.isNotEmpty() && !it.startsWith("[download]") }.takeLast(3).joinToString(" | ")
                        main.post { result.error("ytdlp", "File nahi bani (net toota). ${log.take(250)}", null) }
                    } else {
                        var out = file
                        if (q != "audio" && call.argument<Boolean>("h264") != false && needsConvert(file)) {
                            out = try {
                                convert(id, file)
                            } catch (e: Throwable) {
                                CrashLog.write(ctx, "H.264 convert", e)
                                file // convert na ho sake to asli file hi
                            }
                        }
                        val path = out.absolutePath
                        main.post { result.success(path) }
                    }
                } catch (e: Throwable) {
                    val msg = clean(e)
                    main.post { result.error("ytdlp", msg, null) }
                }
            }
            "h264" -> pool.execute {
                // Kisi bhi downloaded video ko H.264 MP4 banana (browser / direct downloads)
                val f = File(call.argument<String>("path")!!)
                val id = call.argument<String>("id") ?: "h264"
                try {
                    val out = if (f.exists() && needsConvert(f)) convert(id, f) else f
                    val p = out.absolutePath
                    main.post { result.success(p) }
                } catch (e: Throwable) {
                    CrashLog.write(ctx, "H.264 convert", e)
                    val p = f.absolutePath
                    main.post { result.success(p) }
                }
            }
            "cancel" -> {
                try { YoutubeDL.getInstance().destroyProcessById(call.argument<String>("id")!!) } catch (_: Throwable) {}
                result.success(true)
            }
            // App khulte hi bulaya jata hai: init + (2 din baad) background update - purani app jaisa
            "version" -> pool.execute {
                try {
                    ensure()
                    val v = currentVersion()
                    main.post { result.success(v) }
                } catch (e: Throwable) {
                    main.post { result.success(null) }
                }
            }
            "update" -> pool.execute {
                val msg = try { ensure(); doUpdate(wait = false) } catch (e: Throwable) { clean(e) }
                val v = currentVersion()
                main.post { result.success(mapOf("version" to v, "msg" to msg)) }
            }
            else -> result.notImplemented()
        }
    }
}
