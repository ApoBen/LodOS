// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import org.lodos.app.compat.CompatPresets

/**
 * First-run Wine prefix preparation for Windows executables. Pure string logic:
 * no I/O, no device access. The returned bash fragment is meant to be prepended
 * to the launch command; it runs once per prefix (guarded by [MARKER]).
 */
object WinePrefixPlan {
    const val PREFIX = "/root/.wine"
    const val MARKER = ".lodos-ready"
    const val DXVK_SCRIPT = "/opt/lodos/bin/guest-hangover-dxvk.sh"
    const val DXVK_DIR = "/opt/lodos/dxvk"

    /** DXVK is installed only when the compat wrapper asks for it, or auto-selects it with working Vulkan. */
    fun wantsDxvk(wrapper: String, vulkanOk: Boolean): Boolean = when {
        wrapper == "dxvk" -> true
        wrapper.startsWith("auto") -> vulkanOk
        else -> false // wined3d*, unselected*, ""
    }

    /**
     * Bash fragment ending in `&& ` so the caller can append the launch command.
     * Box64 runtime never installs DXVK: the x86 DXVK path is untested, so it is skipped.
     */
    fun prelude(runtime: String, wrapper: String, vulkanOk: Boolean): String {
        val wine = (CompatPresets.launcherFor(runtime) + "wineboot" + "-i").joinToString(" ")
        val dxvk = if (runtime != CompatPresets.RUNTIME_BOX64 && wantsDxvk(wrapper, vulkanOk)) {
            "DXVK_DIR=$DXVK_DIR $DXVK_SCRIPT \"\$WINEPREFIX\" && "
        } else {
            ""
        }
        return "export WINEPREFIX=$PREFIX; [ -f \"\$WINEPREFIX/$MARKER\" ] || { $wine && $dxvk" +
            "touch \"\$WINEPREFIX/$MARKER\"; } && "
    }
}
