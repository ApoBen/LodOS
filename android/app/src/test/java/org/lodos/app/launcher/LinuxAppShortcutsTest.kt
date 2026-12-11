// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.launcher

import java.util.Base64
import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Assert.assertTrue
import org.junit.Test

class LinuxAppShortcutsTest {
    private val png = Base64.getEncoder().encodeToString(byteArrayOf(0x89.toByte(), 'P'.code.toByte(), 'N'.code.toByte(), 'G'.code.toByte(), 1, 2))

    private fun parse(json: String) = LinuxAppShortcuts.parse(JSONObject(json))

    @Test
    fun validAppParses() {
        val r = parse("""{"cmd":"pin_android","kind":"app","desktop_id":"firefox.desktop","name":"Firefox","icon_png_b64":"$png"}""").getOrThrow()
        assertEquals("linux-firefox.desktop", r.id)
        assertEquals("firefox.desktop", r.desktopId)
        assertTrue(r.iconPng!!.size == 6)
    }

    @Test
    fun validGameParses() {
        val r = parse("""{"cmd":"pin_android","kind":"game","steam_appid":"620","name":"Portal 2"}""").getOrThrow()
        assertEquals("game-620", r.id)
        assertEquals("620", r.steamAppId)
    }

    @Test
    fun traversalDesktopIdRejected() {
        assertTrue(parse("""{"kind":"app","desktop_id":"../x.desktop","name":"x"}""").isFailure)
    }

    @Test
    fun nonDigitAppIdRejected() {
        assertTrue(parse("""{"kind":"game","steam_appid":"62a","name":"x"}""").isFailure)
        assertTrue(parse("""{"kind":"game","steam_appid":"1234567890","name":"x"}""").isFailure)
    }

    @Test
    fun badNameRejected() {
        assertTrue(parse("""{"kind":"game","steam_appid":"620","name":"   "}""").isFailure)
        assertTrue(parse("""{"kind":"game","steam_appid":"620","name":"${"a".repeat(65)}"}""").isFailure)
    }

    @Test
    fun nonPngOrOversizeIconRejected() {
        val notPng = Base64.getEncoder().encodeToString(byteArrayOf(1, 2, 3, 4))
        assertTrue(parse("""{"kind":"game","steam_appid":"620","name":"x","icon_png_b64":"$notPng"}""").isFailure)
        val big = Base64.getEncoder().encodeToString(ByteArray(512 * 1024 + 1).also { it[0] = 0x89.toByte(); it[1] = 'P'.code.toByte(); it[2] = 'N'.code.toByte(); it[3] = 'G'.code.toByte() })
        assertTrue(parse("""{"kind":"game","steam_appid":"620","name":"x","icon_png_b64":"$big"}""").isFailure)
    }
}
