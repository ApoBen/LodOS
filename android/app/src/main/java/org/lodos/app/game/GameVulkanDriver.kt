// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import java.io.File

/** Per-game Vulkan driver on Adreno: the phone's own (Qualcomm) or the Turnip library of the APK. */
object GameVulkanDriver {
    const val TURNIP = "turnip"
    const val QUALCOMM = "qualcomm"
    /** Choices of the game settings screen; "" = automatic, today the phone's own driver. */
    val CHOICES = listOf("", TURNIP, QUALCOMM)
    const val LIB = "libvulkan_freedreno.so"

    /**
     * Copies the library out of the APK's folder, where the GameNative wrapper cannot load it, once per APK update.
     * Returns null when this APK has no Turnip or the copy failed.
     */
    fun install(nativeLibDir: File, filesDir: File, apkTime: String): File? = runCatching {
        val source = File(nativeLibDir, LIB)
        if (!source.isFile) return null
        val dir = File(filesDir, "gn/turnip")
        val target = File(dir, LIB)
        val stamp = File(dir, ".apk-stamp")
        if (target.length() == source.length() && stamp.isFile && stamp.readText() == apkTime) return dir
        dir.mkdirs()
        val tmp = File(dir, "$LIB.tmp")
        source.copyTo(tmp, overwrite = true)
        check(tmp.renameTo(target)) { "rename failed" }
        stamp.writeText(apkTime)
        dir
    }.getOrNull()

    /** The path needs its last slash: the wrapper joins it with the name as is. */
    fun env(turnipDir: File, hooksDir: File, gpuName: String): Map<String, String> = buildMap {
        put("ADRENOTOOLS_DRIVER_PATH", "${turnipDir.path}/")
        put("ADRENOTOOLS_DRIVER_NAME", LIB)
        put("ADRENOTOOLS_HOOKS_PATH", hooksDir.path)
        // Must match the Qualcomm driver that shows the picture, else stripes (docs/research/turnip-apk-plan.md).
        if (Regex("\\b740\\b").containsMatchIn(gpuName)) put("FD_DEV_FEATURES", "enable_tp_ubwc_flag_hint=1")
    }
}
