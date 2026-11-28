// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.terminal

import org.lodos.app.guest.GuestLaunch
import org.lodos.app.guest.GuestPaths
import org.lodos.app.guest.GuestSpec
import org.lodos.app.lite.LiteProfile

/** Pure launch description for the interactive Debian shell. */
data class TerminalLaunchSpec(val rootfsPresent: Boolean, val lite: LiteProfile?, val timezone: String) {
    fun guestSpec(paths: GuestPaths): GuestSpec {
        require(rootfsPresent) { "rootfs missing" }
        require(timezone.isNotBlank() && '\n' !in timezone && '\u0000' !in timezone) { "invalid timezone" }
        return GuestSpec(paths, cmd = listOf("/bin/bash", "-l"), lite = lite,
            extraEnv = mapOf("TERM" to "xterm-256color", "TZ" to timezone), workDir = "/root")
    }

    fun argv(paths: GuestPaths): List<String> = GuestLaunch.buildArgv(guestSpec(paths))
    fun env(paths: GuestPaths): Map<String, String> = GuestLaunch.buildEnv(guestSpec(paths))
}
