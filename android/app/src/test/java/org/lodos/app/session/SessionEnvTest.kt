// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import org.junit.Assert.assertTrue
import org.junit.Test

class SessionEnvTest {
    @Test fun gtkEnvironmentPrecedesDbusActivationUpdateInBothSessionScripts() {
        val expected = "export GTK_A11Y=none NO_AT_BRIDGE=1 GIO_USE_VFS=local GIO_USE_NETWORK_MONITOR=base GDK_DEBUG=no-portals GTK_USE_PORTAL=0 GSK_RENDERER=\${LODOS_GSK_RENDERER:-cairo}"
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
        val perfEnv = "export GIO_USE_VOLUME_MONITOR=unix TRACKER_DISABLE=1"
        listOf(
            GuestSessionService.mobileShellScript("[]"),
            GuestSessionService.gnomeShellScript("[]"),
        ).forEach { script ->
            val envIndex = script.indexOf(expected)
            val perfIndex = script.indexOf(perfEnv)
            val dbusIndex = script.indexOf("dbus-update-activation-environment --all")
            assertTrue("missing Firefox/LibreOffice environment export", envIndex >= 0)
            assertTrue("missing volume monitor / tracker environment export", perfIndex >= 0)
            assertTrue("missing D-Bus activation update", dbusIndex >= 0)
            assertTrue("Firefox/LibreOffice environment must precede D-Bus activation update", envIndex < dbusIndex)
            assertTrue("volume monitor / tracker environment must precede D-Bus activation update", perfIndex < dbusIndex)
        }
    }

    @Test fun mobileShellUnsetsSwWsiWhenZeroCopyEnabled() {
        val script = GuestSessionService.mobileShellScript("[]")
        assertTrue(script.contains("unset MESA_VK_WSI_DEBUG"))
        assertTrue(script.contains("LODOS_ZERO_COPY:-1"))
        assertTrue(script.contains("PANVK_KBASE_DMA_HEAP"))
    }

    @Test fun mobileShellPropagatesXwaylandDisplayBeforeDbusUpdateAndEnablesScaleToFit() {
        val script = GuestSessionService.mobileShellScript("[]")
        val displayIdx = script.indexOf("export DISPLAY=")
        val dbusIdx = script.indexOf("dbus-update-activation-environment --all")
        assertTrue("missing DISPLAY propagation", displayIdx >= 0)
        assertTrue("DISPLAY propagation must precede D-Bus activation update", displayIdx < dbusIdx)
        assertTrue("missing phoc scale-to-fit setting", script.contains("gsettings set sm.puri.phoc scale-to-fit true"))
    }

    @Test fun themeCommandsFollowDarkAndLightMode() {
        val dark = GuestSessionService.themeCommands(true)
        assertTrue(dark.contains("color-scheme 'prefer-dark'"))
        assertTrue(dark.contains("gtk-theme 'Adwaita-dark'"))
        assertTrue(dark.contains("ADW_DEBUG_COLOR_SCHEME=prefer-dark"))
        assertTrue("store apps reach the portal", dark.contains("--unset-env=GDK_DEBUG --unset-env=GTK_USE_PORTAL"))
        val light = GuestSessionService.themeCommands(false)
        assertTrue(light.contains("color-scheme 'default'"))
        assertTrue(light.contains("gtk-theme 'Adwaita'"))
        assertTrue(!light.contains("Adwaita-dark"))
        assertTrue(light.contains("ADW_DEBUG_COLOR_SCHEME=prefer-light"))
    }

    @Test fun mobileShellUsesLightSchemeAndLiveThemeSwitchWhenNotDark() {
        val script = GuestSessionService.mobileShellScript("[]", false)
        assertTrue(script.contains("export ADW_DEBUG_COLOR_SCHEME=prefer-light"))
        assertTrue(script.contains("theme-dark|theme-light) "))
        // one helper process serves all commands; the theme commands are files it sources
        assertTrue(script.contains(GuestSessionService.themeCommands(true)))
        assertTrue(script.contains(GuestSessionService.themeCommands(false)))
    }
}
