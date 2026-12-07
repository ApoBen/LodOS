// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.guest

import java.io.File

/**
 * T347: Idempotent provisioning for the non-root guest desktop user `lodos` (uid/gid 1000, HOME=/home/lodos)
 * and unit compatibility so phoc/phosh start cleanly when elogind exits under uid 1000 (T344).
 */
object GuestUserSetup {
    const val USER = GuestLaunch.GUEST_USER
    const val UID = GuestLaunch.GUEST_UID
    const val GID = GuestLaunch.GUEST_GID
    const val HOME = GuestLaunch.GUEST_HOME
    const val HOSTNAME = GuestLaunch.GUEST_HOSTNAME
    private const val BASH_PS1_FALLBACK_MARKER = "# lodos-hostname"
    private const val BASH_PS1_FALLBACK_LINE =
        "[ -n \"\${PS1:-}\" ] && [ -n \"\${HOSTNAME:-}\" ] && PS1=\"\${PS1//\\\\h/\${HOSTNAME}}\" $BASH_PS1_FALLBACK_MARKER"

    /** Guest-side shell fragment mirroring `scripts/pc-guest.sh` setup (T344). */
    val ENSURE_USER_SHELL_SCRIPT: String = """
        if ! getent group $GID >/dev/null 2>&1; then
          groupadd -g $GID $USER
        fi
        if ! getent passwd $UID >/dev/null 2>&1; then
          useradd -M -u $UID -g $GID -d $HOME -s /bin/bash -c "LodOS User" $USER
        fi
        mkdir -p $HOME
        chmod 755 $HOME
        cp -n /etc/skel/.[!.]* $HOME/ 2>/dev/null || true
    """.trimIndent()

    /**
     * Host-side idempotent fallback for already-provisioned rootfses upgrading to non-root desktop sessions.
     * Ensures `/etc/group`, `/etc/passwd`, optional `/etc/shadow`, and `/home/lodos` exist.
     */
    fun ensureLodosUser(rootfs: File) {
        val groupFile = File(rootfs, "etc/group")
        if (groupFile.isFile && !hasNumericId(groupFile, GID)) {
            appendLine(groupFile, "$USER:x:$GID:")
        }
        val passwdFile = File(rootfs, "etc/passwd")
        if (passwdFile.isFile && !hasNumericId(passwdFile, UID)) {
            appendLine(passwdFile, "$USER:x:$UID:$GID:LodOS User:$HOME:/bin/bash")
        }
        val shadowFile = File(rootfs, "etc/shadow")
        if (shadowFile.isFile && shadowFile.readLines().none { it.startsWith("$USER:") }) {
            appendLine(shadowFile, "$USER:*:19000:0:99999:7:::")
        }
        val homeDir = File(rootfs, HOME.removePrefix("/"))
        homeDir.mkdirs()
        homeDir.setReadable(true, false)
        homeDir.setExecutable(true, false)
        val skelDir = File(rootfs, "etc/skel")
        if (skelDir.isDirectory) {
            skelDir.listFiles().orEmpty()
                .filter { it.isFile && it.name.startsWith(".") }
                .forEach { src ->
                    val dst = File(homeDir, src.name)
                    if (!dst.exists()) src.copyTo(dst, overwrite = false)
                }
        }
    }

    /**
     * T459: Set `/etc/hostname` to `lodos`, update `LXC_NAME` in `/etc/hosts`, and ensure bash PS1
     * falls back from `\h` to `$HOSTNAME` when running under proot (where kernel nodename stays `localhost`).
     */
    fun ensureHostname(rootfs: File) {
        val etcDir = File(rootfs, "etc")
        if (etcDir.isDirectory) {
            File(etcDir, "hostname").apply {
                writeText("$HOSTNAME\n")
                setReadable(true, false)
            }
            val hosts = File(etcDir, "hosts")
            if (hosts.isFile) {
                val text = hosts.readText()
                var updated = text.replace("LXC_NAME", HOSTNAME)
                if (!updated.lines().any { it.startsWith("127.0.1.1") }) {
                    val prefix = if (updated.isEmpty() || updated.endsWith("\n")) "" else "\n"
                    updated = "$updated${prefix}127.0.1.1\t$HOSTNAME\n"
                }
                if (updated != text) {
                    hosts.writeText(updated)
                    hosts.setReadable(true, false)
                }
            }
        }
        for (rcRel in listOf("etc/bash.bashrc", "etc/skel/.bashrc", "home/lodos/.bashrc", "root/.bashrc")) {
            val rc = File(rootfs, rcRel)
            if (rc.isFile) {
                val content = rc.readText()
                if (BASH_PS1_FALLBACK_MARKER !in content) {
                    val prefix = if (content.isEmpty() || content.endsWith("\n")) "" else "\n"
                    rc.appendText("$prefix$BASH_PS1_FALLBACK_LINE\n")
                    rc.setReadable(true, false)
                }
            }
        }
    }

    /**
     * T344/T347: Under proot `-i 1000:1000`, elogind exits (root-only login1 policy / `/run/systemd/seats`),
     * while phoc and phosh start cleanly without it. Drop hard elogind/login1 gating from `lodos-phoc.service`
     * so `lodos-init` never skips phoc or stalls 15s waiting on `org.freedesktop.login1`.
     */
    fun patchPhocUnitForNonRoot(unitText: String): String = unitText
        .lineSequence()
        .mapNotNull { line ->
            when {
                line.trim() == "ExecStartPre=/usr/local/lib/lodos/wait-for bus system org.freedesktop.login1" -> null
                line.startsWith("Requires=") -> stripUnitFromDirective(line, "Requires=", "elogind.service")
                line.startsWith("After=") -> stripUnitFromDirective(line, "After=", "elogind.service")
                else -> line
            }
        }
        .joinToString("\n")
        .let { if (unitText.endsWith("\n") && !it.endsWith("\n")) "$it\n" else it }

    private fun stripUnitFromDirective(line: String, prefix: String, unitToRemove: String): String? {
        val kept = line.removePrefix(prefix).trim().split(Regex("\\s+")).filter { it.isNotEmpty() && it != unitToRemove }
        return if (kept.isEmpty()) null else "$prefix${kept.joinToString(" ")}"
    }

    private fun hasNumericId(file: File, id: Int): Boolean =
        file.readLines().any { line ->
            val parts = line.split(':')
            parts.size >= 3 && parts[2] == id.toString()
        }

    private fun appendLine(file: File, line: String) {
        val existing = file.readText()
        val prefix = if (existing.isEmpty() || existing.endsWith("\n")) "" else "\n"
        file.appendText("$prefix$line\n")
    }
}
