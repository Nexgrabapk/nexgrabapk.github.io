package com.wsnex.nexgrab

import android.content.Context
import android.content.Intent
import android.os.Environment
import android.provider.DocumentsContract
import androidx.core.content.pm.ShortcutInfoCompat
import androidx.core.content.pm.ShortcutManagerCompat
import androidx.core.graphics.drawable.IconCompat

/** File ki jagah phone ki Files app mein, aur doosri apps ke Share menu mein NexGrab. */
object Places {
    /** YouTube waghera ka Share: oopar wali qataar (Direct Share). App khulne par ek dafa. */
    fun shareTarget(c: Context) {
        try {
            ShortcutManagerCompat.pushDynamicShortcut(c, ShortcutInfoCompat.Builder(c, "grab")
                .setShortLabel("NexGrab Download")
                .setIcon(IconCompat.createWithResource(c, R.mipmap.ic_launcher))
                .setCategories(setOf("com.wsnex.nexgrab.LINK"))
                .setLongLived(true).setRank(0)
                .setIntent(Intent(Intent.ACTION_MAIN).setClass(c, MainActivity::class.java))
                .build())
        } catch (_: Throwable) {}
    }

    /** "folder" = sahi folder khula, "app" = Files app / Downloads khuli (folder khud chunna hoga), "" = kuch nahi */
    fun open(c: Context, dir: String): String {
        val rel = dir.removePrefix(Environment.getExternalStorageDirectory().path).trim('/')
        fun go(i: Intent) = try { c.startActivity(i.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)); true } catch (_: Throwable) { false }
        if (android.os.Build.MANUFACTURER.equals("samsung", true) &&
            go(Intent("samsung.myfiles.intent.action.LAUNCH_MY_FILES").putExtra("samsung.myfiles.intent.extra.START_PATH", dir))) return "folder"
        val u = DocumentsContract.buildDocumentUri("com.android.externalstorage.documents", "primary:$rel")
        for (p in listOf("com.google.android.documentsui", "com.android.documentsui")) {
            if (go(Intent(Intent.ACTION_VIEW).setPackage(p).setDataAndType(u, DocumentsContract.Document.MIME_TYPE_DIR))) return "folder"
        }
        if (go(Intent(Intent.ACTION_VIEW).setDataAndType(u, DocumentsContract.Document.MIME_TYPE_DIR))) return "app"
        return if (go(Intent(android.app.DownloadManager.ACTION_VIEW_DOWNLOADS))) "app" else ""
    }
}
