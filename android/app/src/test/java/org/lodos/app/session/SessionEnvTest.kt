// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import org.junit.Assert.assertTrue
import org.junit.Test

class SessionEnvTest {
    @Test fun gtkEnvironmentPrecedesDbusActivationUpdateInBothSessionScripts() {
        val expected = "export GTK_A11Y=none NO_AT_BRIDGE=1 GIO_USE_VFS=local GDK_DEBUG=no-portals GTK_USE_PORTAL=0 GSK_RENDERER=\${LODOS_GSK_RENDERER:-cairo}"
        listOf(
            GuestSessionService.mobileShellScript("[]"),
            GuestSessionService.gnomeShellScript("[]"),
        ).forEach { script ->
            val envIndex = script.indexOf(expected)
            val dbusIndex = script.indexOf("dbus-update-activation-environment --all")
            assertTrue("missing GTK environment export", envIndex >= 0)
            assertTrue("missing D-Bus activation update", dbusIndex >= 0)
            assertTrue("GTK environment must precede D-Bus activation update", envIndex < dbusIndex)
        }
    }

    @Test fun appEnvironmentPrecedesDbusActivationUpdateInBothSessionScripts() {
        val expected = "export MOZ_ENABLE_WAYLAND=1 MOZ_DISABLE_CONTENT_SANDBOX=1 SAL_USE_VCLPLUGIN=gtk3"
        listOf(
            GuestSessionService.mobileShellScript("[]"),
            GuestSessionService.gnomeShellScript("[]"),
        ).forEach { script ->
            val envIndex = script.indexOf(expected)
            val dbusIndex = script.indexOf("dbus-update-activation-environment --all")
            assertTrue("missing Firefox/LibreOffice environment export", envIndex >= 0)
            assertTrue("missing D-Bus activation update", dbusIndex >= 0)
            assertTrue("Firefox/LibreOffice environment must precede D-Bus activation update", envIndex < dbusIndex)
        }
    }
}
