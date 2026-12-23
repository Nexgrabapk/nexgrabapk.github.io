package com.wsnex.nexgrab

import android.content.Context
import android.net.Uri
import android.provider.DocumentsContract

/** Download/NexGrab ki wo files jo pichli install ne banai thin (user ke diye hue folder ki ijazat se) */
object OldFiles {
    fun tree(c: Context): Uri? = c.contentResolver.persistedUriPermissions
        .firstOrNull { it.isWritePermission && DocumentsContract.getTreeDocumentId(it.uri).endsWith("/NexGrab") }?.uri

    fun list(c: Context): List<Map<String, Any>>? {
        val t = tree(c) ?: return null
        val out = ArrayList<Map<String, Any>>()
        val kids = DocumentsContract.buildChildDocumentsUriUsingTree(t, DocumentsContract.getTreeDocumentId(t))
        val cols = arrayOf(DocumentsContract.Document.COLUMN_DOCUMENT_ID, DocumentsContract.Document.COLUMN_DISPLAY_NAME,
            DocumentsContract.Document.COLUMN_SIZE)
        c.contentResolver.query(kids, cols, null, null, null)?.use { q ->
            while (q.moveToNext()) out.add(mapOf(
                "uri" to DocumentsContract.buildDocumentUriUsingTree(t, q.getString(0)).toString(),
                "name" to (q.getString(1) ?: ""), "size" to q.getLong(2)))
        }
        return out
    }

    fun delete(c: Context, uris: List<String>): Int = uris.count {
        try { DocumentsContract.deleteDocument(c.contentResolver, Uri.parse(it)) } catch (_: Throwable) { false }
    }
}
