// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.lodos.app.compat.CompatPresets

class WinePrefixPlanTest {
    @Test fun dxvkWrapperAlwaysWantsDxvk() {
        assertTrue(WinePrefixPlan.wantsDxvk("dxvk", vulkanOk = false))
    }

    @Test fun autoWrapperWantsDxvkOnlyWithVulkan() {
        assertTrue(WinePrefixPlan.wantsDxvk("auto", vulkanOk = true))
        assertFalse(WinePrefixPlan.wantsDxvk("auto", vulkanOk = false))
    }

    @Test fun wined3dAndUnselectedNeverWantDxvk() {
        assertFalse(WinePrefixPlan.wantsDxvk("wined3d", vulkanOk = true))
        assertFalse(WinePrefixPlan.wantsDxvk("wined3d-gl", vulkanOk = true))
        assertFalse(WinePrefixPlan.wantsDxvk("unselected", vulkanOk = true))
    }

    @Test fun emptyWrapperNeverWantsDxvk() {
        assertFalse(WinePrefixPlan.wantsDxvk("", vulkanOk = true))
    }

    @Test fun hangoverPreludeRunsWinebootThenDxvkThenMarker() {
        val p = WinePrefixPlan.prelude(CompatPresets.RUNTIME_HANGOVER, "dxvk", vulkanOk = false)
        assertEquals("export WINEPREFIX=/root/.wine; [ -f \"\$WINEPREFIX/.lodos-ready\" ] || { " +
            "/usr/bin/wine wineboot -i && DXVK_DIR=/opt/lodos/dxvk /opt/lodos/bin/guest-hangover-dxvk.sh \"\$WINEPREFIX\" && " +
            "touch \"\$WINEPREFIX/.lodos-ready\"; } && ", p)
    }

    @Test fun hangoverPreludeWithoutDxvkSkipsScript() {
        val p = WinePrefixPlan.prelude(CompatPresets.RUNTIME_HANGOVER, "wined3d", vulkanOk = true)
        assertTrue(p.contains("wineboot -i && touch"))
        assertFalse(p.contains("guest-hangover-dxvk.sh"))
    }

    @Test fun box64PreludeNeverInstallsDxvk() {
        val p = WinePrefixPlan.prelude(CompatPresets.RUNTIME_BOX64, "dxvk", vulkanOk = true)
        assertFalse(p.contains("guest-hangover-dxvk.sh"))
        assertTrue(p.contains("box64 /opt/wine-x86_64/bin/wine64 wineboot -i && touch"))
    }

    @Test fun markerPathIsDoubleQuotedInPrelude() {
        val p = WinePrefixPlan.prelude(CompatPresets.RUNTIME_BOX64, "", vulkanOk = false)
        assertTrue(p.contains("[ -f \"\$WINEPREFIX/.lodos-ready\" ]"))
        assertTrue(p.contains("touch \"\$WINEPREFIX/.lodos-ready\""))
        assertTrue(p.endsWith("} && "))
    }
}
