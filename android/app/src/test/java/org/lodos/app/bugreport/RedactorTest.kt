// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.bugreport

import org.junit.Assert.assertEquals
import org.junit.Test

class RedactorTest {
    @Test fun redactsEmail() = assertEquals("contact <email>", Redactor.redact("contact user@example.com"))

    @Test fun redactsEmulatedStoragePath() = assertEquals("file <sdcard>/...", Redactor.redact("file /storage/emulated/0/Documents/private.txt"))

    @Test fun redactsSdcardPath() = assertEquals("file <sdcard>/...", Redactor.redact("file /sdcard/DCIM/photo.jpg"))

    @Test fun redactsSerialProperties() = assertEquals("ro.serialno=<serial> serial=<serial>", Redactor.redact("ro.serialno=ABC123 serial=xyz"))

    @Test fun redactsNonLoopbackIpv4AndKeepsLoopback() = assertEquals("<ip> 127.0.0.1", Redactor.redact("192.168.1.42 127.0.0.1"))

    @Test fun leavesCleanTextAlone() = assertEquals("startup complete; no private values", Redactor.redact("startup complete; no private values"))
}
