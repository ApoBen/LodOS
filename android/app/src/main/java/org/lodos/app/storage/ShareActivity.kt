// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.storage

import android.app.Activity
import android.content.Intent
import android.net.Uri
import android.os.Bundle
import android.provider.OpenableColumns
import android.util.Log
import android.view.Gravity
import android.widget.Button
import android.widget.LinearLayout
import android.widget.TextView
import java.io.File
import java.io.IOException
import org.lodos.app.R
import org.lodos.app.session.HomeLinks

/** "Share → LodOS": copies the shared files into the Linux download folder. */
class ShareActivity : Activity() {
    private lateinit var body: TextView
    private lateinit var button: Button
    @Volatile private var cancelled = false

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        setFinishOnTouchOutside(false)
        val d = resources.displayMetrics.density
        fun px(v: Int) = (v * d).toInt()
        body = TextView(this).apply { textSize = 16f; setTextColor(0xFFE0E0E0.toInt()) }
        button = Button(this, null, android.R.attr.borderlessButtonStyle).apply {
            isAllCaps = false; textSize = 15f; setTextColor(getColor(R.color.lodos_accent)); setText(R.string.share_cancel); setOnClickListener { finish() }
        }
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            setPadding(px(24), px(20), px(16), px(8))
            addView(TextView(context).apply { setText(R.string.share_title); textSize = 20f; setTextColor(0xFFFFFFFF.toInt()) })
            addView(body, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(12); marginEnd = px(8) })
            addView(LinearLayout(context).apply { gravity = Gravity.END; addView(button) }, LinearLayout.LayoutParams(-1, -2).apply { topMargin = px(8) })
        })
        window.setLayout((resources.displayMetrics.widthPixels * 0.9f).toInt().coerceAtMost(px(440)), -2)

        val home = HomeFiles.of(filesDir).home
        val uris = shared(intent)
        if (!home.isDirectory) return done(getString(R.string.share_no_desktop))
        if (uris.isEmpty()) return done(getString(R.string.share_nothing))
        body.text = getString(R.string.share_running, 0)
        Thread({ copyAll(uris, File(home, HomeLinks.DOWNLOADS).apply { mkdirs() }) }, "share-copy").start()
    }

    override fun onDestroy() { cancelled = true; super.onDestroy() }

    private fun shared(i: Intent): List<Uri> {
        @Suppress("DEPRECATION")
        val all = if (i.action == Intent.ACTION_SEND_MULTIPLE) i.getParcelableArrayListExtra<Uri>(Intent.EXTRA_STREAM).orEmpty()
            else listOfNotNull(i.getParcelableExtra<Uri>(Intent.EXTRA_STREAM))
        // Our own files must not be read with our own rights on behalf of another app.
        return all.filterNotNull().filter { it.scheme == "content" && it.authority?.substringAfterLast('@')?.startsWith(packageName) == false }
    }

    private fun copyAll(uris: List<Uri>, dir: File) {
        val names = mutableListOf<String>()
        var bytes = 0L
        var part: File? = null
        val error = runCatching {
            for (uri in uris) {
                val target = HomeFiles.freeName(dir, name(uri))
                part = target
                (contentResolver.openInputStream(uri) ?: throw IOException("no data")).use { input ->
                    target.outputStream().use { out ->
                        val buf = ByteArray(256 * 1024)
                        var shown = 0L
                        while (true) {
                            if (cancelled) throw IOException("cancelled")
                            val n = input.read(buf)
                            if (n < 0) break
                            out.write(buf, 0, n)
                            bytes += n
                            if (bytes shr 20 != shown) { shown = bytes shr 20; val mb = shown; runOnUiThread { body.text = getString(R.string.share_running, mb) } }
                        }
                    }
                }
                part = null
                names += target.name
            }
        }.exceptionOrNull()
        if (error != null) { part?.delete(); Log.w("LodosShare", "copy failed: ${error.javaClass.simpleName}") }
        else Log.i("LodosShare", "SHARED_FILES=${names.size} bytes=$bytes")
        runOnUiThread {
            if (!isDestroyed) done(if (error == null) getString(R.string.share_done, names.joinToString("\n")) else getString(R.string.share_failed))
        }
    }

    private fun name(uri: Uri): String = runCatching {
        contentResolver.query(uri, arrayOf(OpenableColumns.DISPLAY_NAME), null, null, null)?.use { if (it.moveToFirst()) it.getString(0) else null }
    }.getOrNull() ?: uri.lastPathSegment ?: "file"

    private fun done(text: String) { body.text = text; button.setText(R.string.onboarding_done) }
}
