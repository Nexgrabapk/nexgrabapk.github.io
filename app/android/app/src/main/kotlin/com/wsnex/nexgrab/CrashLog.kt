package com.wsnex.nexgrab

import android.content.Context
import java.io.File
import java.io.PrintWriter
import java.io.StringWriter

/** App crash / error ka record - agli dafa app khulne par dikhaya jata hai. */
object CrashLog {
    private fun file(ctx: Context) = File(ctx.filesDir, "nexgrab_crash.txt")

    fun write(ctx: Context, where: String, e: Throwable) {
        try {
            val sw = StringWriter()
            e.printStackTrace(PrintWriter(sw))
            file(ctx).writeText("[$where] ${android.os.Build.MODEL} Android ${android.os.Build.VERSION.RELEASE}\n$sw".take(6000))
        } catch (_: Throwable) {}
    }

    fun install(ctx: Context) {
        val prev = Thread.getDefaultUncaughtExceptionHandler()
        Thread.setDefaultUncaughtExceptionHandler { t, e ->
            write(ctx, "crash: ${t.name}", e)
            prev?.uncaughtException(t, e)
        }
    }

    fun take(ctx: Context): String? = try {
        val f = file(ctx)
        if (f.exists()) f.readText().also { f.delete() } else null
    } catch (_: Throwable) { null }
}
