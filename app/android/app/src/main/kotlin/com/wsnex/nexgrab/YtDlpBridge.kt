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
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.CountDownLatch
import java.util.concurrent.Executors

/** Phone ke andar yt-dlp + ffmpeg. Server ke baghair 1000+ sites. */
class YtDlpBridge(private val ctx: Context, private val channel: MethodChannel) {
    @Volatile private var ready = false
    @Volatile private var aria = false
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

    /** yt-dlp ko GitHub se naya karo (YouTube har kuch hafte badalta hai). Fail ho to koi baat nahi. */
    private fun autoUpdate(force: Boolean = false) {
        val p = ctx.getSharedPreferences("nexgrab_ytdlp", Context.MODE_PRIVATE)
        val last = p.getLong("lastUpdate", 0L)
        if (!force && System.currentTimeMillis() - last < 2L * 24 * 3600 * 1000) return
        pool.execute {
            try {
                YoutubeDL.getInstance().updateYoutubeDL(ctx, YoutubeDL.UpdateChannel.STABLE)
                p.edit().putLong("lastUpdate", System.currentTimeMillis()).apply()
            } catch (e: Throwable) { CrashLog.write(ctx, "yt-dlp update", e) }
        }
    }

    /** execute + agar purani yt-dlp ki wajah se "no such option" aaye to nayi laga kar dobara */
    private fun exec(r: YoutubeDLRequest, id: String? = null, cb: ((Float, Long, String) -> Unit)? = null) =
        try {
            YoutubeDL.getInstance().execute(r, id, cb)
        } catch (e: Throwable) {
            if ((e.message ?: "").contains("no such option")) {
                resetYtdlp()
                YoutubeDL.getInstance().init_ytdlp(ctx, ytDir)
                autoUpdate(force = true)
                YoutubeDL.getInstance().execute(r, id, cb)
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

    private fun base(r: YoutubeDLRequest, proxy: String?, url: String = "", alt: Boolean = false) {
        // YouTube 403 / "bot nahi ho" par doosre player clients (purani app wala hal)
        if (alt && Regex("youtube\\.com|youtu\\.be").containsMatchIn(url))
            r.addOption("--extractor-args", "youtube:player_client=android_vr,tv,web_safari")
        if (url.isNotEmpty()) cookieFile(url)?.let { r.addOption("--cookies", it.absolutePath) }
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
                val poll = object : Runnable {
                    override fun run() {
                        if (latch.count == 0L) return
                        try {
                            if (t.getProgress(holder) == Transformer.PROGRESS_STATE_AVAILABLE) {
                                channel.invokeMethod("progress", mapOf("id" to id, "p" to holder.progress.toDouble(), "eta" to -1L, "stage" to "convert"))
                            }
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
                    val r = YoutubeDLRequest(call.argument<String>("url")!!)
                    base(r, call.argument<String>("proxy"), call.argument<String>("url")!!, call.argument<Boolean>("alt") == true)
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
                    val q = call.argument<String>("q") ?: "best"
                    // Purani adhoori file rehne do - yt-dlp wahin se aage chalata hai (resume)
                    val dir = File(ctx.cacheDir, "ytdlp/$id").apply { mkdirs() }
                    val r = YoutubeDLRequest(call.argument<String>("url")!!)
                    base(r, call.argument<String>("proxy"), call.argument<String>("url")!!, call.argument<Boolean>("alt") == true)
                    call.argument<String>("referer")?.takeIf { it.startsWith("http") }?.let { r.addOption("--referer", it) }
                    r.addOption("-o", dir.absolutePath + "/%(title).80B.%(ext)s")
                    r.addOption("--restrict-filenames")
                    r.addOption("--no-mtime")
                    r.addOption("--concurrent-fragments", if (call.argument<String>("proxy").isNullOrBlank()) "8" else "4")
                    r.addOption("--newline")
                    r.addOption("--continue")
                    val conns = (call.argument<Int>("conns") ?: 8).coerceIn(1, 16)
                    // aria2c (IDM jaisa) - Tor/SOCKS ke saath nahi chalta, tab yt-dlp khud
                    if (aria && conns > 1 && call.argument<String>("proxy").isNullOrBlank()) {
                        r.addOption("--downloader", "aria2c")
                        r.addOption("--downloader", "m3u8:native")
                        r.addOption("--downloader-args", "aria2c:-x $conns -s $conns -k 1M --file-allocation=none")
                    }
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
            "version" -> pool.execute {
                try {
                    ensure()
                    val v = YoutubeDL.getInstance().version(ctx)
                    main.post { result.success(v) }
                } catch (e: Throwable) {
                    main.post { result.success(null) }
                }
            }
            else -> result.notImplemented()
        }
    }
}
