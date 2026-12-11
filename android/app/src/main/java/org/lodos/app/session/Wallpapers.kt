// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

/**
 * LodOS "Altair" wallpapers (artwork/wallpapers/generate.py), bundled as APK assets.
 * Each size is drawn for its aspect, so the session picks the one matching the output instead of cropping.
 */
object Wallpapers {
    const val ASSET_DIR = "wallpapers"
    const val GUEST_DIR = "usr/share/backgrounds/lodos"
    const val DEFAULT = "$GUEST_DIR/default.jpg"
    const val DEFAULT_URI = "file:///$DEFAULT"
    /** Used by GNOME when the colour scheme is light (picture-uri); dark mode uses [DEFAULT] (picture-uri-dark). */
    const val DEFAULT_LIGHT = "$GUEST_DIR/default-light.jpg"
    const val DEFAULT_LIGHT_URI = "file:///$DEFAULT_LIGHT"
    const val PROPERTIES = "usr/share/gnome-background-properties/lodos-backgrounds.xml"
    /** The old inline wallpaper, removed on upgrade. */
    const val LEGACY_SVG = "usr/share/backgrounds/lodos-default.svg"

    val VARIANTS = listOf("portrait", "tablet", "landscape")
    val THEMES = listOf("dark", "light")

    fun assetName(variant: String, theme: String = "dark") = "altair-$theme-$variant.jpg"

    /** Portrait for tall outputs, tablet for 16:10-ish, landscape for 16:9 and wider. */
    fun variantFor(width: Int, height: Int): String = when {
        height > width -> "portrait"
        height > 0 && width.toDouble() / height < 1.7 -> "tablet"
        else -> "landscape"
    }

    /** Lists the bundled wallpapers in GNOME Settings > Appearance. */
    fun propertiesXml(): String = buildString {
        appendLine("""<?xml version="1.0" encoding="UTF-8"?>""")
        appendLine("""<!DOCTYPE wallpapers SYSTEM "gnome-wp-list.dtd">""")
        appendLine("<wallpapers>")
        VARIANTS.forEach { v ->
            appendLine("  <wallpaper deleted=\"false\">")
            appendLine("    <name>LodOS Altair (${v})</name>")
            appendLine("    <filename>/$GUEST_DIR/${assetName(v, "light")}</filename>")
            appendLine("    <filename-dark>/$GUEST_DIR/${assetName(v, "dark")}</filename-dark>")
            appendLine("    <options>zoom</options>")
            appendLine("  </wallpaper>")
        }
        appendLine("</wallpapers>")
    }
}
