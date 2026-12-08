package com.wsnex.nexgrab

import android.content.ComponentName
import android.content.Context
import android.content.Intent
import android.content.ServiceConnection
import android.os.Handler
import android.os.IBinder
import android.os.Looper
import io.flutter.plugin.common.MethodChannel
import org.torproject.jni.TorService
import java.io.File

/**
 * App ke andar Tor (Orbot ke baghair). SOCKS 9150, HTTP tunnel 8218.
 * Pakistan mein mobile data par Tor ka seedha network aksar band hota hai (10% par atakta hai),
 * is liye khud bridge par jata hai: seedha -> Snowflake -> Meek -> obfs4. Jo chala, agli dafa pehle wahi.
 */
class TorBridge(private val ctx: Context, private val channel: MethodChannel) {
    companion object {
        const val SOCKS = 9150
        const val HTTP = 8218
        private val ORDER = listOf("direct", "snowflake", "meek", "obfs4")

        // Tor Browser ke built-in bridges
        private val BRIDGES = mapOf(
            "snowflake" to listOf(
                "snowflake 192.0.2.4:80 8838024498816A039FCBBAB14E6F40A0843051FA fingerprint=8838024498816A039FCBBAB14E6F40A0843051FA url=https://1098762253.rsc.cdn77.org/ fronts=app.datapacket.com,www.datapacket.com ice=stun:stun.epygi.com:3478,stun:stun.uls.co.za:3478,stun:stun.voipgate.com:3478,stun:stun.mixvoip.com:3478,stun:stun.telnyx.com:3478,stun:stun.hot-chilli.net:3478,stun:stun.fitautomation.net:3478,stun:stun.l.google.com:19302 utls-imitate=hellorandomizedalpn",
                "snowflake 192.0.2.3:80 2B280B23E1107BB62ABFC40DDCC8824814F80A72 fingerprint=2B280B23E1107BB62ABFC40DDCC8824814F80A72 url=https://1098762253.rsc.cdn77.org/ fronts=app.datapacket.com,www.datapacket.com ice=stun:stun.epygi.com:3478,stun:stun.uls.co.za:3478,stun:stun.voipgate.com:3478,stun:stun.mixvoip.com:3478,stun:stun.telnyx.com:3478,stun:stun.hot-chilli.net:3478,stun:stun.fitautomation.net:3478,stun:stun.l.google.com:19302 utls-imitate=hellorandomizedalpn"),
            "meek" to listOf(
                "meek_lite 192.0.2.20:80 url=https://1603026938.rsc.cdn77.org front=www.phpmyadmin.net utls=HelloRandomizedALPN"),
            "obfs4" to listOf(
                "obfs4 51.222.13.177:80 5EDAC3B810E12B01F6FD8050D2FD3E277B289A08 cert=2uplIpLQ0q9+0qMFrK5pkaYRDOe460LL9WHBvatgkuRr/SL31wBOEupaMMJ6koRE6Ld0ew iat-mode=0",
                "obfs4 37.218.245.14:38224 D9A82D2F9C2F65A18407B1D2B764F130847F8B5D cert=bjRaMrr1BRiAW8IE9U5z27fQaYgOhX1UCmOpg2pFpoMvo6ZgQMzLsaTzzQNTlm7hNcb+Sg iat-mode=0",
                "obfs4 146.57.248.225:22 10A6CD36A537FCE513A322361547444B393989F0 cert=K1gDtDAIcUfeLqbstggjIw2rtgIKqdIhUlHp82XRqNSq/mtAjp1BIC9vHKJ2FAEpGssTPw iat-mode=0"),
        )
    }

    private var service: TorService? = null
    private var conn: ServiceConnection? = null
    private val main = Handler(Looper.getMainLooper())
    private var pt: IPtProxy.Controller? = null
    private var ptMethod = ""
    private val prefs = ctx.getSharedPreferences("nexgrab_tor", Context.MODE_PRIVATE)

    @Volatile private var state = "off"
    @Volatile private var progress = 0
    @Volatile private var mode = "direct"
    @Volatile private var gen = 0          // har nayi koshish ka number (purani watch band ho)
    private var tried = mutableListOf<String>()
    /** Har raaste ka nateeja (user ko dikhane ke liye) */
    private val log = mutableListOf<String>()
    private fun label(m: String) = when (m) { "direct" -> "Seedha"; "snowflake" -> "Snowflake"; "meek" -> "Meek"; else -> "obfs4" }

    fun start() {
        if (conn != null || state == "starting") { emit(); return }
        tried = mutableListOf()
        log.clear()
        val last = prefs.getString("mode", "direct") ?: "direct"
        launch(if (last in ORDER) last else "direct")
    }

    /** Ek mode (seedha ya bridge) se Tor chalao */
    private fun launch(m: String) {
        mode = m; tried.add(m)
        state = "starting"; progress = 0; emit()
        val myGen = ++gen
        Thread {
            try {
                val rc = StringBuilder("SocksPort $SOCKS IsolateSOCKSAuth\nHTTPTunnelPort $HTTP\nMaxCircuitDirtiness 3600\n" +
                    // Jin mulkon mein umar-check qanoon hai wahan ke exit par video sites 451/403 deti hain
                    "ExcludeExitNodes {us},{gb},{fr},{au},{de},{it},{ca}\nStrictNodes 0\n")
                if (m != "direct") {
                    val method = when (m) { "meek" -> "meek_lite"; "obfs4" -> "obfs4"; else -> "snowflake" }
                    val c = startTransport(method)
                    if (c == null) {
                        log.add("${label(m)}: bridge shuru nahi hua${if (ptErr.isNotEmpty()) " ($ptErr)" else ""}")
                        if (myGen == gen) main.post { next() }
                        return@Thread
                    }
                    pt = c; ptMethod = method
                    rc.append("UseBridges 1\nClientTransportPlugin $method socks5 127.0.0.1:${c.port(method)}\n")
                    BRIDGES[m]!!.forEach { rc.append("Bridge ").append(it).append('\n') }
                }
                val f = TorService.getTorrc(ctx)
                f.parentFile?.mkdirs()
                f.writeText(rc.toString())
                main.post { if (myGen == gen) bind(myGen) }
            } catch (e: Throwable) {
                CrashLog.write(ctx, "Tor start", e)
                if (myGen == gen) next()
            }
        }.start()
    }

    @Volatile private var ptErr = ""

    private fun startTransport(method: String): IPtProxy.Controller? {
        ptErr = ""
        val dirs = listOf(File(ctx.filesDir, "pt"), File(ctx.cacheDir, "pt-" + System.currentTimeMillis()))
        for ((i, dir) in dirs.withIndex()) {
            try {
                if (i > 0) dir.deleteRecursively()
                dir.mkdirs()
                val c = try { IPtProxy.IPtProxy.newController(dir.absolutePath, false, false, "ERROR", null) } catch (_: Throwable) { null }
                    ?: try { IPtProxy.Controller(dir.absolutePath, false, false, "ERROR", null) } catch (_: Throwable) { null }
                    ?: continue
                c.start(method, "")
                if (c.port(method) <= 0L) { try { c.stop(method) } catch (_: Throwable) {}; continue }
                return c
            } catch (e: Throwable) {
                ptErr = (e.message ?: e.toString()).take(80)
                CrashLog.write(ctx, "Tor bridge $method", e)
            }
        }
        return null
    }

    private fun bind(myGen: Int) {
        val c = object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
                try {
                    service = (binder as TorService.LocalBinder).service
                    watch(myGen)
                } catch (e: Throwable) {
                    CrashLog.write(ctx, "Tor connect", e)
                    log.add("${label(mode)}: Tor service nahi chali")
                    if (myGen == gen) next()
                }
            }
            override fun onServiceDisconnected(name: ComponentName?) {
                service = null
                if (myGen == gen && state == "on") { state = "off"; emit() }
            }
        }
        conn = c
        try {
            if (!ctx.bindService(Intent(ctx, TorService::class.java), c, Context.BIND_AUTO_CREATE)) { conn = null; next() }
        } catch (e: Throwable) {
            CrashLog.write(ctx, "Tor bind", e)
            conn = null; next()
        }
    }

    /** Is mode ke liye kitna intezar: seedha 50 sec (atak jaye to bridge), bridge 150 sec */
    private fun watch(myGen: Int) {
        Thread {
            val t0 = System.currentTimeMillis()
            var best = 0; var bestAt = t0
            val limit = if (mode == "direct") 50_000L else 240_000L
            val stall = if (mode == "direct") 25_000L else 75_000L
            while (myGen == gen && conn != null) {
                try {
                    val s = service?.torControlConnection?.getInfo("status/bootstrap-phase") ?: ""
                    Regex("PROGRESS=(\\d+)").find(s)?.let { progress = it.groupValues[1].toInt() }
                    if (progress > best) { best = progress; bestAt = System.currentTimeMillis() }
                    if (progress >= 100) {
                        state = "on"; prefs.edit().putString("mode", mode).apply(); emit(); return@Thread
                    }
                    emit()
                } catch (_: Throwable) {}
                val now = System.currentTimeMillis()
                // aage nahi barh raha (atka hua) -> agla tareeqa
                if ((now - t0 > limit && now - bestAt > stall) || now - t0 > 420_000L) {
                    log.add("${label(mode)}: $best% par ruka")
                    main.post { if (myGen == gen) next() }
                    return@Thread
                }
                try { Thread.sleep(700) } catch (_: Throwable) {}
            }
        }.start()
    }

    /** Agla tareeqa (bridge) try karo; sab ho gaye to error */
    private fun next() {
        val m = ORDER.firstOrNull { it !in tried }
        shutdown()
        if (m == null) { state = "error"; progress = 0; emit(); return }
        main.postDelayed({ if (state != "off") launch(m) }, 1500)
    }

    private fun shutdown() {
        gen++
        conn?.let { try { ctx.unbindService(it) } catch (_: Throwable) {} }
        conn = null
        service = null
        try { ctx.stopService(Intent(ctx, TorService::class.java)) } catch (_: Throwable) {}
        try { if (ptMethod.isNotEmpty()) pt?.stop(ptMethod) } catch (_: Throwable) {}
        pt = null; ptMethod = ""
    }

    fun stop() {
        shutdown()
        state = "off"; progress = 0; emit()
    }

    fun status(): Map<String, Any> =
        mapOf("state" to state, "progress" to progress, "socks" to SOCKS, "http" to HTTP, "mode" to mode,
            "log" to log.joinToString("\n"))

    private fun emit() {
        val s = status()
        main.post { try { channel.invokeMethod("status", s) } catch (_: Throwable) {} }
    }
}
