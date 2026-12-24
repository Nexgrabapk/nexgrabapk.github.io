package com.wsnex.nexgrab

import java.io.File
import java.io.FileOutputStream
import java.nio.ByteBuffer
import me.zhanghai.android.libarchive.Archive
import me.zhanghai.android.libarchive.ArchiveEntry

/** RAR (4 aur 5) / 7z ke andar ki files: libarchive */
object Archives {
    @Volatile var stop = false

    /** movie.part1.rar ho to baqi hisse bhi */
    private fun volumes(path: String): Array<ByteArray> {
        val m = Regex("^(.*\\.part)(0*)1(\\.rar)$", RegexOption.IGNORE_CASE).find(path) ?: return arrayOf(path.toByteArray())
        val width = m.groupValues[2].length + 1
        val out = ArrayList<ByteArray>()
        var i = 1
        while (true) {
            val f = File(m.groupValues[1] + i.toString().padStart(width, '0') + m.groupValues[3])
            if (!f.exists()) break
            out.add(f.path.toByteArray()); i++
        }
        return out.toTypedArray()
    }

    private fun <T> open(path: String, use: (Long) -> T): T {
        val a = Archive.readNew()
        try {
            Archive.setCharset(a, "UTF-8".toByteArray())
            Archive.readSupportFilterAll(a)
            Archive.readSupportFormatAll(a)
            Archive.readOpenFileNames(a, volumes(path), 65536)
            return use(a)
        } finally {
            Archive.free(a)
        }
    }

    private fun name(e: Long): String =
        ArchiveEntry.pathnameUtf8(e) ?: ArchiveEntry.pathname(e)?.let { String(it) } ?: ""

    fun list(path: String): List<Map<String, Any>> = open(path) { a ->
        val out = ArrayList<Map<String, Any>>()
        while (true) {
            val e = Archive.readNextHeader(a)
            if (e == 0L) break
            val n = name(e)
            if (ArchiveEntry.filetype(e) == ArchiveEntry.AE_IFDIR || n.endsWith("/")) continue
            out.add(mapOf("name" to n, "size" to ArchiveEntry.size(e), "locked" to ArchiveEntry.isEncrypted(e)))
        }
        out
    }

    fun extract(path: String, want: String, to: String) {
        stop = false
        open(path) { a ->
            while (true) {
                val e = Archive.readNextHeader(a)
                if (e == 0L) throw Exception("Ye file archive mein nahi mili")
                if (name(e) != want) continue
                FileOutputStream(to).use { o ->
                    val b = ByteBuffer.allocateDirect(256 * 1024)
                    while (true) {
                        if (stop) throw Exception("Rok diya")
                        b.clear()
                        Archive.readData(a, b)
                        if (b.position() == 0) break
                        b.flip()
                        while (b.hasRemaining()) o.channel.write(b)
                    }
                }
                break
            }
        }
    }
}
