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
 *  - android.txt: written here (Android -> Linux); the session script's helper loop runs wl-copy on change.
 *  - linux.txt: written by the session script's helper loop when LodOS leaves the front (Linux -> Android); read here.
 * Sync happens only while LodOS is in front (Android 10+ limits clipboard access in background).
 * shortcut: plain text only, no images; upgrade = add image/png MIME via a file in the same dir.
 */
object ClipboardBridge {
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

    /** Creates the exchange folder and removes the watcher process of older versions. */
    fun installGuest(rootfs: File) {
        File(rootfs, "usr/local/bin/lodos-clip-sync").delete()
        File(rootfs, "home/lodos/.config/autostart/lodos-clip.desktop").delete()
        guestDir(rootfs).mkdirs()
    }

    /** LodOS leaves the front: fetch what was copied in Linux so that it can be pasted in Android apps. */
    fun fetchFromLinux(ctx: Context, rootfs: File) {
        val file = File(guestDir(rootfs), LINUX_FILE)
        val fifo = File(ctx.filesDir, "run/cmd")
        if (!fifo.exists()) return
        Thread({
            runCatching {
                val before = file.lastModified()
                val fd = android.system.Os.open(fifo.path, android.system.OsConstants.O_WRONLY or android.system.OsConstants.O_NONBLOCK, 0)
                java.io.FileOutputStream(fd).use { it.write("clip-out\n".toByteArray()) }
                for (i in 0 until 30) { if (file.lastModified() != before) break; Thread.sleep(100) }
                if (file.lastModified() != before) android.os.Handler(ctx.mainLooper).post { sync(ctx, rootfs) }
            }
        }, "clip-out").start()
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

}
