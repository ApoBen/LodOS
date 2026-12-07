package org.lodos.app.setup

import org.junit.Assert.assertEquals
import org.junit.Test

class InstallOverlayModeTest {
    @Test fun firstLaunchShowsInstall() {
        assertEquals(InstallOverlayMode.Mode.INSTALL, InstallOverlayMode.mode(false, false))
    }

    @Test fun completedInstallShowsStarting() {
        assertEquals(InstallOverlayMode.Mode.STARTING, InstallOverlayMode.mode(true, false))
    }

    @Test fun activeAptShowsInstallEvenAfterCompletion() {
        assertEquals(InstallOverlayMode.Mode.INSTALL, InstallOverlayMode.mode(true, true))
    }
}
