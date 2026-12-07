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

/** App ke andar Tor chalata hai (Orbot ke baghair). SOCKS 9150, HTTP tunnel 8218. */
class TorBridge(private val ctx: Context, private val channel: MethodChannel) {
    companion object {
        const val SOCKS = 9150
        const val HTTP = 8218
    }

    private var service: TorService? = null
    private var conn: ServiceConnection? = null
    private val main = Handler(Looper.getMainLooper())

    @Volatile private var state = "off"
    @Volatile private var progress = 0

    fun start() {
        if (conn != null) { emit(); return }
        try {
            val rc = TorService.getTorrc(ctx)
            rc.parentFile?.mkdirs()
            rc.writeText("SocksPort $SOCKS IsolateSOCKSAuth\nHTTPTunnelPort $HTTP\nMaxCircuitDirtiness 3600\n" +
                // Jin mulkon mein umar-check qanoon hai wahan ke exit par video sites 451/403 deti hain
                "ExcludeExitNodes {us},{gb},{fr},{au},{de},{it},{ca}\nStrictNodes 0\nCircuitBuildTimeout 30\nLearnCircuitBuildTimeout 0\n")
        } catch (_: Throwable) {}
        state = "starting"; progress = 0; emit()
        val c = object : ServiceConnection {
            override fun onServiceConnected(name: ComponentName?, binder: IBinder?) {
                try {
                    service = (binder as TorService.LocalBinder).service
                    watch()
                } catch (e: Throwable) {
                    CrashLog.write(ctx, "Tor connect", e)
                    state = "error"; emit()
                }
            }
            override fun onServiceDisconnected(name: ComponentName?) {
                service = null; state = "off"; emit()
            }
        }
        conn = c
        try {
            val ok = ctx.bindService(Intent(ctx, TorService::class.java), c, Context.BIND_AUTO_CREATE)
            if (!ok) { conn = null; state = "error"; emit() }
        } catch (e: Throwable) {
            CrashLog.write(ctx, "Tor start", e)
            conn = null; state = "error"; emit()
        }
    }

    private fun watch() {
        Thread {
            var tries = 0
            while (conn != null && tries < 360) {
                try {
                    val cc = service?.torControlConnection
                    if (cc != null) {
                        val s = cc.getInfo("status/bootstrap-phase") ?: ""
                        val m = Regex("PROGRESS=(\\d+)").find(s)
                        if (m != null) progress = m.groupValues[1].toInt()
                        if (progress >= 100) { state = "on"; emit(); return@Thread }
                        emit()
                    }
                } catch (_: Throwable) {}
                try { Thread.sleep(500) } catch (_: Throwable) {}
                tries++
            }
            if (conn != null && state != "on") { state = "error"; emit() }
        }.start()
    }

    fun stop() {
        conn?.let { try { ctx.unbindService(it) } catch (_: Throwable) {} }
        conn = null
        service = null
        try { ctx.stopService(Intent(ctx, TorService::class.java)) } catch (_: Throwable) {}
        state = "off"; progress = 0; emit()
    }

    fun status(): Map<String, Any> =
        mapOf("state" to state, "progress" to progress, "socks" to SOCKS, "http" to HTTP)

    private fun emit() {
        val s = status()
        main.post { try { channel.invokeMethod("status", s) } catch (_: Throwable) {} }
    }
}
