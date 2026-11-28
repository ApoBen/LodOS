// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.settings

import org.junit.Assert.assertEquals
import org.junit.Assert.assertNull
import org.junit.Test

class DriverImportStateTest {
    private val uri = "content://com.android.providers.downloads.documents/document/msg%3A42"

    @Test fun nullIsNullBothWays() {
        assertNull(DriverImportState.toBundleValue(null))
        assertNull(DriverImportState.fromBundleValue(null))
    }

    @Test fun roundTripPreservesUri() {
        val saved = DriverImportState.toBundleValue(uri)
        assertEquals(uri, DriverImportState.fromBundleValue(saved))
    }

    @Test fun garbageIsRejected() {
        assertNull(DriverImportState.fromBundleValue(""))
        assertNull(DriverImportState.fromBundleValue("   "))
        assertNull(DriverImportState.fromBundleValue("not a uri"))
        assertNull(DriverImportState.fromBundleValue("file:///etc/passwd"))
        assertNull(DriverImportState.fromBundleValue("content://x\n\u0000"))
        assertNull(DriverImportState.toBundleValue("javascript:alert(1)"))
    }
}
