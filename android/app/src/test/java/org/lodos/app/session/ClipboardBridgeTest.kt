// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import org.junit.Assert.assertEquals
import org.junit.Test

class ClipboardBridgeTest {
    private val none = ClipboardBridge.Action.None

    @Test fun firstRunOnlyRecordsState() {
        assertEquals(none, ClipboardBridge.decide(null, "a", "b"))
    }

    @Test fun androidChangeGoesToLinux() {
        assertEquals(ClipboardBridge.Action.ToLinux("new"), ClipboardBridge.decide("old", "new", "old"))
    }

    @Test fun linuxChangeGoesToAndroid() {
        assertEquals(ClipboardBridge.Action.ToAndroid("new"), ClipboardBridge.decide("old", "old", "new"))
    }

    @Test fun bothChangedAndroidWins() {
        assertEquals(ClipboardBridge.Action.ToLinux("a"), ClipboardBridge.decide("old", "a", "b"))
    }

    @Test fun echoOfLastSyncedTextDoesNotLoop() {
        assertEquals(none, ClipboardBridge.decide("same", "same", "same"))
    }

    @Test fun missingSidesAreIgnored() {
        assertEquals(none, ClipboardBridge.decide("x", null, null))
        assertEquals(ClipboardBridge.Action.ToAndroid("y"), ClipboardBridge.decide("x", null, "y"))
    }
}
