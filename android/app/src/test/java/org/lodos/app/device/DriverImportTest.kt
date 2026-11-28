// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.device

import org.junit.Assert.*
import org.junit.Test

class DriverImportTest {
    /** Builds a minimal ELF64 little-endian shared-object header. */
    private fun elf(machine: Int = 183, elfClass: Int = 2, eType: Int = 3): ByteArray {
        val b = ByteArray(DriverImport.LIB_HEADER_BYTES)
        b[0] = 0x7f; b[1] = 'E'.code.toByte(); b[2] = 'L'.code.toByte(); b[3] = 'F'.code.toByte()
        b[4] = elfClass.toByte()
        b[5] = 1 // little endian
        b[6] = 1 // EV_CURRENT
        b[16] = eType.toByte()
        b[18] = (machine and 0xff).toByte(); b[19] = (machine shr 8).toByte()
        return b
    }

    @Test fun goodAarch64SharedObjectAccepted() {
        assertEquals(DriverImport.Result.Ok(Unit), DriverImport.validateLib(elf()))
    }

    @Test fun x86_64RejectedAsWrongArchitecture() {
        val r = DriverImport.validateLib(elf(machine = 62))
        assertTrue(r is DriverImport.Result.Err)
        assertTrue((r as DriverImport.Result.Err).reason.contains("architecture"))
    }

    @Test fun thirtyTwoBitRejected() {
        val r = DriverImport.validateLib(elf(elfClass = 1, machine = 40))
        assertTrue(r is DriverImport.Result.Err)
        assertTrue((r as DriverImport.Result.Err).reason.contains("32-bit"))
    }

    @Test fun nonElfRejected() {
        val text = "#!/bin/sh\necho hello\n".toByteArray().copyOf(DriverImport.LIB_HEADER_BYTES)
        val r = DriverImport.validateLib(text)
        assertTrue(r is DriverImport.Result.Err)
        assertTrue((r as DriverImport.Result.Err).reason.contains("not an ELF"))
    }

    @Test fun truncatedHeaderRejected() {
        assertTrue(DriverImport.validateLib(elf().copyOf(10)) is DriverImport.Result.Err)
    }

    @Test fun executableNotSharedObjectRejected() {
        assertTrue(DriverImport.validateLib(elf(eType = 2)) is DriverImport.Result.Err)
    }

    @Test fun icdLibraryPathRewrittenToGuestPath() {
        val json = """{
  "file_format_version": "1.0.0",
  "ICD": {
    "library_path": "libvulkan_panfrost.so",
    "api_version": "1.3.0"
  }
}"""
        val r = DriverImport.validateIcd(json)
        assertTrue(r is DriverImport.Result.Ok)
        val out = (r as DriverImport.Result.Ok).value
        assertTrue(out.contains("\"library_path\": \"/opt/lodos-gpu/panvk/libvulkan_panfrost.so\""))
        assertTrue(out.contains("\"api_version\": \"1.3.0\""))
        assertTrue(out.contains("\"file_format_version\": \"1.0.0\""))
    }

    @Test fun icdLibraryPathMissingRejected() {
        val r = DriverImport.validateIcd("""{"file_format_version":"1.0.0","ICD":{"api_version":"1.3.0"}}""")
        assertTrue(r is DriverImport.Result.Err)
        assertTrue((r as DriverImport.Result.Err).reason.contains("library_path"))
    }

    @Test fun icdWithoutIcdObjectRejected() {
        assertTrue(DriverImport.validateIcd("""{"library_path":"x.so"}""") is DriverImport.Result.Err)
    }

    @Test fun icdNotJsonObjectRejected() {
        assertTrue(DriverImport.validateIcd("hello") is DriverImport.Result.Err)
    }

    @Test fun planNamesMatchGuestGpuEnv() {
        val p = DriverImport.plan()
        assertEquals(GuestGpuEnv.PANVK_LIB, p.libFile)
        assertEquals(GuestGpuEnv.PANVK_ICD_JSON, p.icdFile)
        assertEquals("/opt/lodos-gpu/panvk/libvulkan_panfrost.so", p.guestLibPath)
    }
}
