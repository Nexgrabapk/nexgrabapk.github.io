package com.wsnex.nexgrab

import android.content.Context
import android.os.Handler
import android.os.Looper
import com.yausername.ffmpeg.FFmpeg
import com.yausername.youtubedl_android.YoutubeDL
import com.yausername.youtubedl_android.YoutubeDLRequest
import io.flutter.plugin.common.MethodCall
import io.flutter.plugin.common.MethodChannel
import java.io.File
import java.util.concurrent.Executors

/** Phone ke andar yt-dlp + ffmpeg. Server ke baghair 1000+ sites. */
class YtDlpBridge(private val ctx: Context, private val channel: MethodChannel) {
    @Volatile private var ready = false
    private val main = Handler(Looper.getMainLooper())
    private val pool = Executors.newCachedThreadPool()

    private fun ensure() {
        if (ready) return
        synchronized(this) {
            if (!ready) {
                YoutubeDL.getInstance().init(ctx)
                try { FFmpeg.getInstance().init(ctx) } catch (e: Throwable) { CrashLog.write(ctx, "ffmpeg init", e) }
                ready = true
            }
        }
    }

    private fun clean(e: Throwable): String {
        val m = (e.message ?: e.toString()).lines().filter { it.contains("ERROR") }.lastOrNull()
            ?: (e.message ?: e.toString()).lines().lastOrNull { it.isNotBlank() } ?: e.toString()
        return m.replace("ERROR: ", "").replace(Regex("\\u001B\\[[0-9;]*m"), "").take(400)
    }

    private fun base(r: YoutubeDLRequest, proxy: String?) {
        r.addOption("--no-playlist")
        r.addOption("--no-warnings")
        r.addOption("--no-check-certificates")
        r.addOption("--geo-bypass")
        r.addOption("--socket-timeout", "40")
        r.addOption("--retries", "3")
        if (!proxy.isNullOrBlank()) r.addOption("--proxy", proxy)
    }

    fun handle(call: MethodCall, result: MethodChannel.Result) {
        when (call.method) {
            "info" -> pool.execute {
                try {
                    ensure()
                    val r = YoutubeDLRequest(call.argument<String>("url")!!)
                    base(r, call.argument<String>("proxy"))
                    r.addOption("-J")
                    val resp = YoutubeDL.getInstance().execute(r)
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
                    val dir = File(ctx.cacheDir, "ytdlp/$id").apply { deleteRecursively(); mkdirs() }
                    val r = YoutubeDLRequest(call.argument<String>("url")!!)
                    base(r, call.argument<String>("proxy"))
                    r.addOption("-o", dir.absolutePath + "/%(title).80B.%(ext)s")
                    r.addOption("--restrict-filenames")
                    r.addOption("--no-mtime")
                    r.addOption("--concurrent-fragments", "4")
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
                    YoutubeDL.getInstance().execute(r, id) { progress, eta, _ ->
                        main.post {
                            try { channel.invokeMethod("progress", mapOf("id" to id, "p" to progress.toDouble(), "eta" to eta)) } catch (_: Throwable) {}
                        }
                    }
                    val file = dir.listFiles()?.filter { it.isFile && !it.name.endsWith(".part") && !it.name.endsWith(".ytdl") }
                        ?.maxByOrNull { it.length() }
                    if (file == null) {
                        main.post { result.error("ytdlp", "File nahi bani", null) }
                    } else {
                        main.post { result.success(file.absolutePath) }
                    }
                } catch (e: Throwable) {
                    val msg = clean(e)
                    main.post { result.error("ytdlp", msg, null) }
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
