// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.storage

import android.content.Context
import android.database.Cursor
import android.database.MatrixCursor
import android.os.CancellationSignal
import android.os.ParcelFileDescriptor
import android.provider.DocumentsContract
import android.provider.DocumentsContract.Document
import android.provider.DocumentsContract.Root
import android.provider.DocumentsProvider
import android.webkit.MimeTypeMap
import java.io.File
import java.io.FileNotFoundException
import org.lodos.app.R

/** Shows the Linux home folder in Android's Files app. Other apps get only what the user picks there; no storage permission. */
class HomeDocumentsProvider : DocumentsProvider() {
    private val files by lazy { HomeFiles.of(context!!.filesDir) }

    override fun onCreate() = true

    override fun queryRoots(projection: Array<out String>?): Cursor {
        val c = MatrixCursor(projection ?: arrayOf(Root.COLUMN_ROOT_ID, Root.COLUMN_DOCUMENT_ID, Root.COLUMN_TITLE, Root.COLUMN_SUMMARY,
            Root.COLUMN_FLAGS, Root.COLUMN_ICON, Root.COLUMN_AVAILABLE_BYTES))
        if (files.home.isDirectory) c.newRow().add(Root.COLUMN_ROOT_ID, ROOT).add(Root.COLUMN_DOCUMENT_ID, HOME)
            .add(Root.COLUMN_TITLE, context!!.getString(R.string.app_name)).add(Root.COLUMN_SUMMARY, context!!.getString(R.string.files_root_summary))
            .add(Root.COLUMN_FLAGS, Root.FLAG_SUPPORTS_CREATE or Root.FLAG_SUPPORTS_IS_CHILD or Root.FLAG_LOCAL_ONLY)
            .add(Root.COLUMN_ICON, R.drawable.ic_launcher).add(Root.COLUMN_AVAILABLE_BYTES, files.home.usableSpace)
        return c
    }

    override fun queryDocument(documentId: String, projection: Array<out String>?): Cursor =
        MatrixCursor(projection ?: COLUMNS).also { row(it, files.content(path(documentId))) }

    override fun queryChildDocuments(parentDocumentId: String, projection: Array<out String>?, sortOrder: String?): Cursor {
        val c = MatrixCursor(projection ?: COLUMNS)
        files.children(path(parentDocumentId)).forEach { row(c, it) }
        c.setNotificationUri(context!!.contentResolver, childrenUri(parentDocumentId))
        return c
    }

    private fun row(c: MatrixCursor, f: File) {
        val home = f == files.home
        val change = if (home) 0 else Document.FLAG_SUPPORTS_DELETE or Document.FLAG_SUPPORTS_RENAME
        c.newRow().add(Document.COLUMN_DOCUMENT_ID, documentId(f))
            .add(Document.COLUMN_DISPLAY_NAME, if (home) context!!.getString(R.string.app_name) else f.name)
            .add(Document.COLUMN_MIME_TYPE, mime(f)).add(Document.COLUMN_SIZE, if (f.isFile) f.length() else null)
            .add(Document.COLUMN_LAST_MODIFIED, f.lastModified())
            .add(Document.COLUMN_FLAGS, change or if (f.isDirectory) Document.FLAG_DIR_SUPPORTS_CREATE else Document.FLAG_SUPPORTS_WRITE)
    }

    override fun getDocumentType(documentId: String): String = mime(files.content(path(documentId)))

    override fun isChildDocument(parentDocumentId: String, documentId: String): Boolean =
        parentDocumentId == HOME || documentId == parentDocumentId || documentId.startsWith("$parentDocumentId/")

    override fun openDocument(documentId: String, mode: String, signal: CancellationSignal?): ParcelFileDescriptor =
        ParcelFileDescriptor.open(files.content(path(documentId)).also { if (!it.isFile) throw FileNotFoundException(documentId) },
            ParcelFileDescriptor.parseMode(mode))

    override fun createDocument(parentDocumentId: String, mimeType: String, displayName: String): String {
        val f = files.create(path(parentDocumentId), displayName, mimeType == Document.MIME_TYPE_DIR)
        changed(parentDocumentId)
        return documentId(f)
    }

    override fun renameDocument(documentId: String, displayName: String): String =
        documentId(files.rename(path(documentId), displayName)).also { changed(parent(documentId)) }

    override fun deleteDocument(documentId: String) {
        files.delete(path(documentId))
        revokeDocumentPermission(documentId)
        changed(parent(documentId))
    }

    private fun changed(parentId: String) = context!!.contentResolver.notifyChange(childrenUri(parentId), null)
    private fun childrenUri(id: String) = DocumentsContract.buildChildDocumentsUri(authority(context!!), id)
    private fun parent(id: String) = documentId(files.file(path(id)).parentFile!!)
    private fun path(id: String) = if (id == HOME) "" else id.removePrefix("$HOME/").also { if (it == id) throw FileNotFoundException(id) }
    private fun documentId(f: File) = files.id(f).let { if (it.isEmpty()) HOME else "$HOME/$it" }
    private fun mime(f: File) = if (f.isDirectory) Document.MIME_TYPE_DIR
        else MimeTypeMap.getSingleton().getMimeTypeFromExtension(f.extension.lowercase()) ?: "application/octet-stream"

    companion object {
        private const val ROOT = "home"
        private const val HOME = "home"
        private val COLUMNS = arrayOf(Document.COLUMN_DOCUMENT_ID, Document.COLUMN_DISPLAY_NAME, Document.COLUMN_MIME_TYPE,
            Document.COLUMN_SIZE, Document.COLUMN_LAST_MODIFIED, Document.COLUMN_FLAGS)

        fun authority(ctx: Context) = ctx.packageName + ".files"

        /** The home folder appears after setup: tell the Files app. */
        fun rootsChanged(ctx: Context) = ctx.contentResolver.notifyChange(DocumentsContract.buildRootsUri(authority(ctx)), null)
    }
}
