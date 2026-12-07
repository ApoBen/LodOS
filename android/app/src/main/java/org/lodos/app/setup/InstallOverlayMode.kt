// SPDX-License-Identifier: GPL-3.0-or-later
package org.lodos.app.setup

/** Chooses the user-facing overlay mode without depending on Android. */
object InstallOverlayMode {
    enum class Mode { INSTALL, STARTING }

    fun mode(firstInstallDone: Boolean, aptActive: Boolean): Mode =
        if (!firstInstallDone || aptActive) Mode.INSTALL else Mode.STARTING
}
