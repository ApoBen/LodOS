// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.launcher

import android.content.Context
import android.graphics.Bitmap
import android.graphics.BitmapFactory
import android.graphics.Color
import android.graphics.drawable.Drawable
import android.graphics.drawable.GradientDrawable
import android.graphics.drawable.StateListDrawable
import android.net.Uri
import android.util.Log
import java.io.File
import java.io.InputStream
import java.text.DateFormat
import java.util.Date
import java.util.Locale
import org.lodos.app.compat.CompatPresets
import org.lodos.app.lite.AndroidDeviceSpec
import org.lodos.app.lite.LiteMode
import org.lodos.app.lite.LiteModeStore
import org.lodos.app.settings.LodosSettings
import org.lodos.app.settings.LodosSettingsStore

/** Shared Android-side UI helpers for the game launcher (lite mode, focusables, presets, covers). */
internal object LauncherUiSupport {
    const val COLOR_BG = 0xFF121212.toInt()
    const val COLOR_SURFACE = 0xFF1E1E1E.toInt()
    const val COLOR_SURFACE_ALT = 0xFF262626.toInt()
    const val COLOR_BORDER = 0xFF333333.toInt()
    const val COLOR_PRIMARY = 0xFF1976D2.toInt()
    const val COLOR_PRIMARY_PRESSED = 0xFF1565C0.toInt()
    const val COLOR_DANGER = 0xFFB71C1C.toInt()
    const val COLOR_DANGER_PRESSED = 0xFF8E0000.toInt()
    const val COLOR_ACCENT = 0xFF90CAF9.toInt()
    const val COLOR_TEXT_PRIMARY = Color.WHITE
    const val COLOR_TEXT_SECONDARY = 0xFFB0BEC5.toInt()
    const val COLOR_ERROR_BG = 0xFF3E1A1A.toInt()
    const val COLOR_ERROR_TEXT = 0xFFEF9A9A.toInt()

    fun isLiteMode(context: Context): Boolean {
        val settingsLite = LodosSettingsStore(context).read().liteMode
        if (settingsLite == LodosSettings.LITE_ON) return true
        if (settingsLite == LodosSettings.LITE_OFF) return false
        val tier = LiteMode.classify(AndroidDeviceSpec.read(context))
        return LiteMode.override(tier, LiteModeStore(context).userForce).isLite
    }

    fun loadCompatPresets(context: Context): CompatPresets? = runCatching {
        context.assets.open("presets.json").bufferedReader(Charsets.UTF_8).use { reader ->
            CompatPresets.parse(reader.readText())
        }
    }.onFailure {
        Log.w(GameLaunchContract.LOG_TAG, "Could not load presets.json: ${it.message}")
    }.getOrNull()

    fun dp(context: Context, value: Int): Int =
        (value * context.resources.displayMetrics.density).toInt()

    fun cardBackground(context: Context): Drawable = GradientDrawable().apply {
        setColor(COLOR_SURFACE)
        cornerRadius = dp(context, 10).toFloat()
        setStroke(dp(context, 1), COLOR_BORDER)
    }

    fun bannerBackground(context: Context, color: Int, strokeColor: Int): Drawable = GradientDrawable().apply {
        setColor(color)
        cornerRadius = dp(context, 8).toFloat()
        setStroke(dp(context, 1), strokeColor)
    }

    /** High-contrast focusable button background for touch, keyboard, and gamepad D-pad navigation. */
    fun focusableButtonBg(
        context: Context,
        normalColor: Int,
        pressedColor: Int,
        radiusDp: Int = 8,
    ): Drawable {
        val radius = dp(context, radiusDp).toFloat()
        val focusStroke = dp(context, 2)
        val focused = GradientDrawable().apply {
            setColor(pressedColor)
            cornerRadius = radius
            setStroke(focusStroke, COLOR_ACCENT)
        }
        val pressed = GradientDrawable().apply {
            setColor(pressedColor)
            cornerRadius = radius
        }
        val normal = GradientDrawable().apply {
            setColor(normalColor)
            cornerRadius = radius
            setStroke(dp(context, 1), COLOR_BORDER)
        }
        return StateListDrawable().apply {
            addState(intArrayOf(android.R.attr.state_pressed), pressed)
            addState(intArrayOf(android.R.attr.state_focused), focused)
            addState(intArrayOf(), normal)
        }
    }

    /** Deterministic dark accent color for a game without a cover image. */
    fun coverTintForName(name: String): Int {
        val palette = intArrayOf(
            0xFF1A237E.toInt(),
            0xFF004D40.toInt(),
            0xFF4A148C.toInt(),
            0xFF3E2723.toInt(),
            0xFF0D47A1.toInt(),
            0xFF1B5E20.toInt(),
            0xFF311B92.toInt(),
            0xFF263238.toInt(),
        )
        val idx = (name.hashCode() and Int.MAX_VALUE) % palette.size
        return palette[idx]
    }

    fun initialsForName(name: String): String {
        val words = name.trim().split(Regex("\\s+")).filter { it.isNotEmpty() }
        if (words.isEmpty()) return "?"
        val raw = if (words.size == 1) {
            words[0].take(2)
        } else {
            "${words[0].first()}${words[1].first()}"
        }
        return raw.uppercase(Locale.getDefault())
    }

    fun formatTimestamp(timestampMs: Long): String =
        DateFormat.getDateTimeInstance(DateFormat.MEDIUM, DateFormat.SHORT).format(Date(timestampMs))

    /** Decode an optional cover image safely with downsampling to avoid heavy memory usage. */
    fun decodeCoverBitmap(context: Context, cover: String, maxWidthPx: Int, maxHeightPx: Int): Bitmap? {
        fun openStream(): InputStream? = runCatching {
            if (cover.contains("://")) {
                context.contentResolver.openInputStream(Uri.parse(cover))
            } else {
                val file = File(cover)
                if (file.isFile && file.canRead()) file.inputStream() else null
            }
        }.getOrNull()

        val bounds = BitmapFactory.Options().apply { inJustDecodeBounds = true }
        openStream()?.use { BitmapFactory.decodeStream(it, null, bounds) } ?: return null
        if (bounds.outWidth <= 0 || bounds.outHeight <= 0) return null

        var sample = 1
        while ((bounds.outWidth / sample) > maxWidthPx * 2 || (bounds.outHeight / sample) > maxHeightPx * 2) {
            sample *= 2
        }
        val opts = BitmapFactory.Options().apply {
            inSampleSize = sample
            inPreferredConfig = Bitmap.Config.RGB_565
        }
        return openStream()?.use { BitmapFactory.decodeStream(it, null, opts) }
    }
}
