// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.guest

import java.io.File
import java.io.InputStream

/** App-side twin of scripts/guest-setup.sh step 3: installs the bundled systemctl3.py as guest /usr/local/bin/systemctl. */
object SystemctlShim {
    const val TARGET = "usr/local/bin/systemctl"
    const val ASSET = "systemctl3.py"
    /** The shim's interpreter; must match scripts/guest-setup.sh PKGS. */
    val REQUIRED_PACKAGES = listOf("python3-minimal", "libpython3-stdlib")

    /** Overwrites on every start: a single small file, so no sha check (shortcut: re-copies each start, upgrade to sha compare if it grows). */
    fun install(rootfs: File, source: () -> InputStream) {
        val target = File(rootfs, TARGET)
        target.parentFile?.mkdirs()
        source().use { input -> target.outputStream().use(input::copyTo) }
        check(target.setExecutable(true, false) || target.canExecute()) { "cannot mark $TARGET executable" }
    }
}
