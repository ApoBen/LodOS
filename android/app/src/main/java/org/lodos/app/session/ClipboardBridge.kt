// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import android.content.ClipData
import android.content.ClipboardManager
import android.content.Context
import java.io.File

/**
 * T500: shared text clipboard between Android and the Linux guest.
 *
 * Exchange files live in guest ~/.lodos-clip (host: rootfs/home/lodos/.lodos-clip):
 *  - android.txt: written here (Android -> Linux); guest helper [GUEST_SCRIPT] runs wl-copy on change.
 *  - linux.txt: written by the guest helper via `wl-paste --watch` (Linux -> Android); read here.
 * Sync happens only while LodOS is in front (Android 10+ limits clipboard access in background).
 * shortcut: plain text only, no images; upgrade = add image/png MIME via a file in the same dir.
 */
object ClipboardBridge {
    const val GUEST_SCRIPT = "/usr/local/bin/lodos-clip-sync"
    private const val DIR = ".lodos-clip"
    private const val ANDROID_FILE = "android.txt"
    private const val LINUX_FILE = "linux.txt"

    /** Text the bridge last exchanged in either direction; null = not yet initialised. */
    @Volatile private var last: String? = null

    /** Sync decision: what to do given the last synced text and the current text on both sides. */
    sealed interface Action {
        data object None : Action
        data class ToLinux(val text: String) : Action
        data class ToAndroid(val text: String) : Action
    }

    /** Android wins when both sides changed. First run (last == null) only records state, never clobbers. */
    fun decide(last: String?, android: String?, linux: String?): Action {
        if (last == null) return Action.None
        if (android != null && android != last) return Action.ToLinux(android)
        if (linux != null && linux != last) return Action.ToAndroid(linux)
        return Action.None
    }

    fun guestDir(rootfs: File) = File(rootfs, "home/lodos/$DIR")

    /** Installs the guest helper and its XDG autostart entry (idempotent, runs on every session start). */
    fun installGuest(rootfs: File) {
        val bin = File(rootfs, GUEST_SCRIPT.removePrefix("/")).apply { parentFile.mkdirs() }
        bin.writeText(GUEST_SCRIPT_TEXT)
        bin.setExecutable(true, false)
        File(rootfs, "home/lodos/.config/autostart/lodos-clip.desktop").apply {
            parentFile.mkdirs()
            writeText("[Desktop Entry]\nType=Application\nName=LodOS clipboard\nExec=$GUEST_SCRIPT\nNoDisplay=true\n")
        }
        guestDir(rootfs).mkdirs()
    }

    /** Called on Activity resume (LodOS in front) and when Android's clipboard changes while in front. */
    fun sync(ctx: Context, rootfs: File) {
        val dir = guestDir(rootfs).takeIf { it.isDirectory } ?: return
        val cm = ctx.getSystemService(ClipboardManager::class.java) ?: return
        val android = cm.primaryClip?.takeIf { it.itemCount > 0 }?.getItemAt(0)?.text?.toString()
        val linux = File(dir, LINUX_FILE).takeIf { it.isFile }?.readText()
        when (val a = decide(last, android, linux)) {
            is Action.ToLinux -> { File(dir, ANDROID_FILE).writeText(a.text); last = a.text }
            is Action.ToAndroid -> { cm.setPrimaryClip(ClipData.newPlainText("LodOS", a.text)); last = a.text }
            Action.None -> if (last == null) last = android ?: linux
        }
    }

    private val GUEST_SCRIPT_TEXT = """#!/bin/sh
# T500: Linux side of the LodOS clipboard bridge (Android side: ClipboardBridge.kt).
D="${'$'}HOME/.lodos-clip"; mkdir -p "${'$'}D"
wl-paste --no-newline --watch sh -c 'cat > "${'$'}0.tmp" && mv "${'$'}0.tmp" "${'$'}0"' "${'$'}D/linux.txt" &
last=""
while sleep 1; do
  [ -f "${'$'}D/android.txt" ] || continue
  c=${'$'}(cat "${'$'}D/android.txt")
  if [ "${'$'}c" != "${'$'}last" ]; then last=${'$'}c; printf '%s' "${'$'}c" | wl-copy; fi
done
"""
}
