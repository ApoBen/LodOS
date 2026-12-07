// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.steam

import org.junit.Assert.assertEquals
import org.junit.Test

class SteamConnectArgsTest {
    @Test fun parsesLobbyIdFallbackAndConnectString() {
        assertEquals(listOf("+connect_lobby", "109775241234"), SteamConnectArgs.parseConnectArgs("", 109775241234L))
        assertEquals(
            listOf("+connect", "192.168.1.10:27015", "+password", "secret pass"),
            SteamConnectArgs.parseConnectArgs("+connect 192.168.1.10:27015 +password \"secret pass\""),
        )
    }

    @Test fun mergeReplacesStaleConnectArgs() {
        val merged = SteamConnectArgs.mergeLaunchArgs(
            existingArgs = listOf("-fullscreen", "+connect_lobby", "111", "-novid"),
            connectString = "+connect_lobby 222",
        )
        assertEquals(listOf("-fullscreen", "-novid", "+connect_lobby", "222"), merged)
    }
}
