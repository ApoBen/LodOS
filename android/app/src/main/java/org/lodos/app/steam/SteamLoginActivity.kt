// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.steam

import android.app.Activity
import android.graphics.Bitmap
import android.graphics.Color
import android.os.Bundle
import android.widget.ImageView
import android.widget.LinearLayout
import android.widget.TextView
import com.google.zxing.BarcodeFormat
import com.google.zxing.qrcode.QRCodeWriter
import kotlinx.coroutines.CoroutineScope
import kotlinx.coroutines.Dispatchers
import kotlinx.coroutines.Job
import kotlinx.coroutines.cancel
import kotlinx.coroutines.delay
import kotlinx.coroutines.launch
import org.lodos.steam.SteamLib

/** Steam QR login (scan with the Steam mobile app). Credential fallback intentionally not implemented. */
class SteamLoginActivity : Activity() {
    private val scope = CoroutineScope(Dispatchers.Main)
    private lateinit var status: TextView
    private lateinit var qr: ImageView
    private var qrJob: Job? = null

    override fun onCreate(savedInstanceState: Bundle?) {
        super.onCreate(savedInstanceState)
        status = TextView(this).apply { textSize = 18f; setPadding(32, 32, 32, 32) }
        qr = ImageView(this).apply { adjustViewBounds = true }
        setContentView(LinearLayout(this).apply {
            orientation = LinearLayout.VERTICAL
            addView(status); addView(qr, LinearLayout.LayoutParams(-1, -2))
        })
        if (SteamLib.isLoggedIn()) { status.text = "Giriş yapıldı"; return }
        status.text = "Steam'e bağlanılıyor..."
        SteamLib.listen(
            onQr = { url -> runOnUiThread { status.text = "Steam mobil uygulamasıyla QR'ı okut"; qr.setImageBitmap(render(url)) } },
            onConnected = { startQr() },
            onLogonEnded = { ok, msg -> runOnUiThread { status.text = if (ok) "Giriş yapıldı" else "Giriş başarısız: $msg" } },
        )
        SteamLib.startService(this)
        startQr()
    }

    // The service creates its client asynchronously; retry until connected, then begin the QR session.
    private fun startQr() {
        if (qrJob?.isActive == true) return
        qrJob = scope.launch {
            while (!SteamLib.isConnected()) delay(500)
            SteamLib.startQr()
        }
    }

    private fun render(url: String): Bitmap {
        val n = 512
        val m = QRCodeWriter().encode(url, BarcodeFormat.QR_CODE, n, n)
        return Bitmap.createBitmap(n, n, Bitmap.Config.RGB_565).also { b ->
            for (x in 0 until n) for (y in 0 until n) b.setPixel(x, y, if (m[x, y]) Color.BLACK else Color.WHITE)
        }
    }

    override fun onDestroy() {
        SteamLib.unlisten()
        scope.cancel()
        super.onDestroy()
    }
}
