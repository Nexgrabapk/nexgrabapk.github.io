package com.wsnex.nexgrab

import android.app.NotificationChannel
import android.app.NotificationManager
import android.app.PendingIntent
import android.app.Service
import android.content.Intent
import android.content.Context
import android.content.pm.ServiceInfo
import android.net.wifi.WifiManager
import android.os.Build
import android.os.IBinder
import android.os.PowerManager
import androidx.core.app.NotificationCompat

/** Downloads chalte waqt app ko background mein zinda rakhta hai (notification ke saath). */
class KeepAliveService : Service() {
    companion object {
        @Volatile private var me: KeepAliveService? = null

        /** Service chal rahi hai to notification badlo aur true */
        fun refresh(i: Intent): Boolean {
            val s = me ?: return false
            return try {
                s.getSystemService(NotificationManager::class.java).notify(7, s.build(i))
                true
            } catch (_: Throwable) { false }
        }
    }

    override fun onBind(intent: Intent?): IBinder? = null

    private var wake: PowerManager.WakeLock? = null
    private var wifi: WifiManager.WifiLock? = null

    /** Screen lock / doosri app khuli ho tab bhi CPU aur WiFi jagte rahein */
    private fun hold() {
        try {
            if (wake == null) {
                wake = (getSystemService(Context.POWER_SERVICE) as PowerManager)
                    .newWakeLock(PowerManager.PARTIAL_WAKE_LOCK, "NexGrab:downloads").apply { setReferenceCounted(false); acquire(6 * 60 * 60 * 1000L) }
            }
            if (wifi == null) {
                @Suppress("DEPRECATION")
                wifi = (applicationContext.getSystemService(Context.WIFI_SERVICE) as WifiManager)
                    .createWifiLock(WifiManager.WIFI_MODE_FULL_HIGH_PERF, "NexGrab:wifi").apply { setReferenceCounted(false); acquire() }
            }
        } catch (_: Throwable) {}
    }

    @Volatile private var awake = false

    /**
     * Android 14+ par WiFi lock sirf tab chalta hai jab app saamne ho. Doosri app khulte hi WiFi power-save mein chala
     * jata hai aur download ki speed gir jati hai. Is liye peeche hone par apne hi router ko har 50 ms ek chhota
     * (1 byte) packet: radio jagta rehta hai. Net ka data istemal nahi hota, sirf WiFi par, sirf download ke dauran.
     */
    private fun keepWifiAwake() {
        if (awake) return
        awake = true
        Thread({
            var sock: java.net.DatagramSocket? = null
            var gw: java.net.InetAddress? = null
            var look = 0L
            while (awake) {
                try {
                    if (NexEngine.visible) { Thread.sleep(1000); continue }
                    val now = android.os.SystemClock.elapsedRealtime()
                    if (now > look) {
                        look = now + 20_000
                        gw = gateway()
                    }
                    val g = gw
                    if (g == null) { Thread.sleep(2000); continue }
                    val s = sock ?: java.net.DatagramSocket().also { sock = it }
                    s.send(java.net.DatagramPacket(byteArrayOf(0), 1, g, 9))
                    Thread.sleep(50)
                } catch (_: InterruptedException) {
                } catch (_: Throwable) {
                    try { sock?.close() } catch (_: Throwable) {}
                    sock = null
                    try { Thread.sleep(3000) } catch (_: Throwable) {}
                }
            }
            try { sock?.close() } catch (_: Throwable) {}
        }, "nx-wifi").apply { isDaemon = true; start() }
    }

    /** WiFi par hon to router ka pata, warna null */
    private fun gateway(): java.net.InetAddress? {
        val cm = getSystemService(Context.CONNECTIVITY_SERVICE) as android.net.ConnectivityManager
        val n = cm.activeNetwork ?: return null
        if (cm.getNetworkCapabilities(n)?.hasTransport(android.net.NetworkCapabilities.TRANSPORT_WIFI) != true) return null
        return cm.getLinkProperties(n)?.routes?.firstOrNull { it.isDefaultRoute && it.gateway is java.net.Inet4Address }?.gateway
    }

    override fun onDestroy() {
        awake = false
        me = null
        try { wake?.release() } catch (_: Throwable) {}
        try { wifi?.release() } catch (_: Throwable) {}
        wake = null
        wifi = null
        super.onDestroy()
    }

    private fun build(intent: Intent?): android.app.Notification {
        val text = intent?.getStringExtra("text") ?: "Downloads chal rahe hain"
        val title = intent?.getStringExtra("title") ?: "NexGrab"
        val progress = intent?.getIntExtra("progress", -1) ?: -1
        val nm = getSystemService(NotificationManager::class.java)
        if (Build.VERSION.SDK_INT >= 26) {
            nm.createNotificationChannel(
                NotificationChannel("nexgrab_bg", "Downloads", NotificationManager.IMPORTANCE_LOW)
            )
        }
        val open = Intent(this, MainActivity::class.java).addFlags(Intent.FLAG_ACTIVITY_SINGLE_TOP)
        val pi = PendingIntent.getActivity(
            this, 0, open, PendingIntent.FLAG_IMMUTABLE or PendingIntent.FLAG_UPDATE_CURRENT
        )
        return NotificationCompat.Builder(this, "nexgrab_bg")
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(title)
            .setContentText(text)
            .setProgress(100, if (progress < 0) 0 else progress, progress < 0)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(pi)
            .build()
    }

    /** Android 15+: background mein 6 ghante ki hadd. Na ruken to app crash - ruk kar user ko batao */
    override fun onTimeout(startId: Int, fgsType: Int) {
        me = null
        try {
            val i = Intent().putExtra("title", "NexGrab").putExtra("text", "Phone ne 6 ghante baad roka - app kholein, wahin se chalega").putExtra("progress", 0)
            getSystemService(NotificationManager::class.java).notify(8, build(i))
        } catch (_: Throwable) {}
        stopSelf()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
        val n = build(intent)
        try {
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(7, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(7, n)
        }
        } catch (_: Throwable) {
            // Android ne background se ijazat nahi di: app khulne par download khud chalega
            stopSelf()
            return START_NOT_STICKY
        }
        me = this
        hold()
        keepWifiAwake()
        // intent null = phone ne app maari thi aur ab service dobara chalai: engine uthao, downloads khud wahin se
        if (intent == null) try { NexEngine.ensure(applicationContext) } catch (_: Throwable) {}
        return START_STICKY
    }
}
