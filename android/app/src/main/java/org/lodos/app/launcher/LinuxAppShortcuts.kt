// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.launcher

import android.content.Context
import android.content.Intent
import android.content.pm.ShortcutInfo
import android.graphics.BitmapFactory
import android.graphics.drawable.Icon
import android.net.Uri
import android.util.Log
import java.io.File
import org.json.JSONObject
import org.lodos.app.GameActivity
import org.lodos.app.LinuxAppActivity

/** Guest -> Android request to pin a home-screen shortcut for a Linux app or a Steam game. */
data class PinRequest(
    val id: String,
    val name: String,
    val kind: String,
    val desktopId: String?,
    val steamAppId: String?,
    val iconPng: ByteArray?,
)

object LinuxAppShortcuts {
    const val CMD = "pin_android"
    const val TAG = "LodOS.Pin"
    private const val MAX_ICON_BYTES = 512 * 1024
    val DESKTOP_ID_RE = Regex("^[A-Za-z0-9._-]+\\.desktop$")
    private val APP_ID_RE = Regex("[0-9]{1,9}")

    /** Pure validation of a `{"cmd":"pin_android",...}` request; never touches Android APIs. */
    fun parse(json: JSONObject): Result<PinRequest> {
        val name = json.optString("name")
        if (name.isBlank() || name.length > 64) return Result.failure(IllegalArgumentException("bad name"))
        val iconPng = json.optString("icon_png_b64", "").takeIf { it.isNotEmpty() }?.let {
            runCatching { java.util.Base64.getDecoder().decode(it) }.getOrElse {
                return Result.failure(IllegalArgumentException("bad icon base64"))
            }
        }
        if (iconPng != null) {
            val png = byteArrayOf(0x89.toByte(), 'P'.code.toByte(), 'N'.code.toByte(), 'G'.code.toByte())
            if (iconPng.size > MAX_ICON_BYTES || !iconPng.copyOf(4).contentEquals(png)) {
                return Result.failure(IllegalArgumentException("icon must be a PNG <= 512 KiB"))
            }
        }
        return when (val kind = json.optString("kind")) {
            "app" -> {
                val desktopId = json.optString("desktop_id")
                if (!DESKTOP_ID_RE.matches(desktopId)) return Result.failure(IllegalArgumentException("bad desktop_id"))
                Result.success(PinRequest("linux-$desktopId", name, kind, desktopId, null, iconPng))
            }
            "game" -> {
                val appId = json.optString("steam_appid")
                if (!APP_ID_RE.matches(appId)) return Result.failure(IllegalArgumentException("bad steam_appid"))
                Result.success(PinRequest("game-$appId", name, kind, null, appId, iconPng))
            }
            else -> Result.failure(IllegalArgumentException("kind must be app or game"))
        }
    }

    /** Throws IllegalArgumentException when a game is not installed; the socket server reports it. */
    fun pin(context: Context, req: PinRequest) {
        val iconFile = File(context.filesDir, "pin-icons/${req.id}.png")
        req.iconPng?.let { iconFile.parentFile?.mkdirs(); iconFile.writeBytes(it) }
        val icon = req.iconPng?.let { Icon.createWithBitmap(BitmapFactory.decodeByteArray(it, 0, it.size)) }
            ?: Icon.createWithResource(context.packageName, context.applicationInfo.icon)
        val intent = when (req.kind) {
            "app" -> Intent(context, LinuxAppActivity::class.java)
                .setAction(Intent.ACTION_VIEW)
                // shortcut: distinct data URI so each app gets its own recents task, upgrade = none needed
                .setData(Uri.parse("lodos-app:${req.id}"))
                .putExtra("desktop_id", req.desktopId)
                .putExtra("app_name", req.name)
            else -> {
                val exe = org.lodos.steam.SteamLib.exeOf(req.steamAppId!!.toInt())
                require(exe.isNotBlank()) { "game not installed" }
                Intent(context, GameActivity::class.java)
                    .putExtra(GameLaunchContract.EXTRA_EXE, exe)
                    .putExtra(GameLaunchContract.EXTRA_NAME, req.name)
                    .putExtra(GameLaunchContract.EXTRA_STEAM_APPID, req.steamAppId.toInt())
            }
        }.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK)
        val info = ShortcutInfo.Builder(context, req.id)
            .setShortLabel(req.name)
            .setIcon(icon)
            .setIntent(intent)
            .build()
        val sm = context.getSystemService(android.content.pm.ShortcutManager::class.java)
        sm.pushDynamicShortcut(info)
        if (sm.isRequestPinShortcutSupported) sm.requestPinShortcut(info, null)
        Log.i(TAG, "PIN_REQUESTED id=${req.id}")
    }
}
