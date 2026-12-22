// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

/**
 * Hides date, clock and battery of phosh's top bar: Android shows them already. The bar itself stays, so a tap or a
 * swipe down still opens the quick settings. phosh is GTK3 and reads the user's gtk.css; the selectors exist only there.
 */
object PhoshTopBar {
    private const val MARK = "LodOS: hidden phosh top bar"

    // Appended once; the user's own rules in the file are kept.
    internal val SCRIPT = """
        lodos_css="${'$'}{XDG_CONFIG_HOME:-${'$'}HOME/.config}/gtk-3.0/gtk.css"
        if ! grep -qs '$MARK' "${'$'}lodos_css"; then
          { mkdir -p "${'$'}{lodos_css%/*}" && cat >> "${'$'}lodos_css"; } <<'LODOS_CSS' || true
        /* $MARK */
        #top-bar > *, phosh-top-panel .phosh-topbar-clock, phosh-top-panel .phosh-topbar-date { opacity: 0; }
        LODOS_CSS
        fi
    """.trimIndent()
}
