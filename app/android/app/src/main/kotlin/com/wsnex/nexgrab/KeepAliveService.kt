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

    override fun onDestroy() {
        try { wake?.release() } catch (_: Throwable) {}
        try { wifi?.release() } catch (_: Throwable) {}
        wake = null
        wifi = null
        super.onDestroy()
    }

    override fun onStartCommand(intent: Intent?, flags: Int, startId: Int): Int {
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
        val n = NotificationCompat.Builder(this, "nexgrab_bg")
            .setSmallIcon(android.R.drawable.stat_sys_download)
            .setContentTitle(title)
            .setContentText(text)
            .setProgress(100, if (progress < 0) 0 else progress, progress < 0)
            .setOngoing(true)
            .setOnlyAlertOnce(true)
            .setContentIntent(pi)
            .build()
        if (Build.VERSION.SDK_INT >= 29) {
            startForeground(7, n, ServiceInfo.FOREGROUND_SERVICE_TYPE_DATA_SYNC)
        } else {
            startForeground(7, n)
        }
        hold()
        return START_NOT_STICKY
    }
}
