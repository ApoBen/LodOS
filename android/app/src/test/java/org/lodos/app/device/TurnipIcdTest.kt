// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.device

import org.json.JSONObject
import org.junit.Assert.assertEquals
import org.junit.Test

class TurnipIcdTest {
    @Test fun emitsValidJson() {
        val parsed = JSONObject(TurnipIcd.icdJson("/data/app/lib"))
        assertEquals("1.0.0", parsed.getString("file_format_version"))
        assertEquals(true, parsed.has("ICD"))
    }

    @Test fun libraryPathUsesNativeLibDir() {
        val icd = JSONObject(TurnipIcd.icdJson("/data/app/lib")).getJSONObject("ICD")
        assertEquals("/data/app/lib/libvulkan_freedreno.so", icd.getString("library_path"))
    }

    @Test fun apiVersionComesFromTurnipManifest() {
        val icd = JSONObject(TurnipIcd.icdJson("/native")).getJSONObject("ICD")
        assertEquals("1.4.0", icd.getString("api_version"))
    }
}
