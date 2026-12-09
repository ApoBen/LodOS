// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.bugreport

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class RedactorTest {
    @Test fun redactsEmail() = assertEquals("contact <email>", Redactor.redact("contact user@example.com"))

    @Test fun redactsEmulatedStoragePath() = assertEquals("file <sdcard>/...", Redactor.redact("file /storage/emulated/0/Documents/private.txt"))

    @Test fun redactsSdcardPath() = assertEquals("file <sdcard>/...", Redactor.redact("file /sdcard/DCIM/photo.jpg"))

    @Test fun redactsSerialProperties() = assertEquals("ro.serialno=<serial> serial=<serial>", Redactor.redact("ro.serialno=ABC123 serial=xyz"))

    @Test fun redactsNonLoopbackIpv4AndKeepsLoopback() = assertEquals("<ip> 127.0.0.1", Redactor.redact("192.168.1.42 127.0.0.1"))

    @Test fun leavesCleanTextAlone() = assertEquals("startup complete; no private values", Redactor.redact("startup complete; no private values"))

    // ---- T502: steam persona/account names ----

    @Test fun redactsPersonaNameAssignment() {
        assertEquals("steam-status persona_name=<steam-user> logged_in=true", Redactor.redact("steam-status persona_name=CoolPlayer42 logged_in=true"))
        assertEquals("Steam persona name = <steam-user>", Redactor.redact("Steam persona name = CoolPlayer42"))
    }

    @Test fun redactsQuotedSteamAccountNames() {
        assertEquals("""{"account_name": "<steam-user>", "steamuser": '<steam-user>'}""", Redactor.redact("""{"account_name": "john_doe99", "steamuser": 'alice'}"""))
    }

    @Test fun redactsSteam64IdButKeepsShortNumbers() {
        val r = Redactor.redact("steamid=76561198123456789 uid=12345")
        assertFalse("leaked steam id in: $r", r.contains("76561198123456789"))
        assertTrue(r.contains("<steam-id>"))
        assertTrue(r.contains("uid=12345"))
    }

    // ---- T502: wine paths and user names ----

    @Test fun redactsHomePathsOnAndroidAndHost() {
        assertEquals("/home/<user>/x", Redactor.redact("/home/alice/x"))
        assertEquals("/Users/<user>/x", Redactor.redact("/Users/bob/x"))
        assertEquals("/data/data/org.lodos.app/rootfs/home/<user>/x", Redactor.redact("/data/data/org.lodos.app/rootfs/home/debian/x"))
    }

    @Test fun redactsWindowsUserProfilePaths() {
        assertEquals("C:\\Users\\<user>\\AppData", Redactor.redact("C:\\Users\\carol\\AppData"))
        assertEquals("C:\\windows\\profiles\\<user>", Redactor.redact("C:\\windows\\profiles\\dave\\tmp"))
    }

    @Test fun redactsWinePrefixProfileNameButKeepsPathShape() {
        val r = Redactor.redact("WINEPREFIX=/data/data/org.lodos.app/files/wineprefixes/elderrich/drive_c")
        assertEquals("WINEPREFIX=/data/data/org.lodos.app/files/wineprefixes/<user>/drive_c", r)
    }

    @Test fun wineLogLineFullyRedacted() {
        val r = Redactor.redact("fixme:service: scmgr CreateServiceW failed for SteamUserService (persona_name=SteamUser123)")
        assertFalse("leaked persona in: $r", r.contains("SteamUser123"))
        assertTrue(r.contains("<steam-user>"))
    }
}
