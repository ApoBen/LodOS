// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import java.io.File

/**
 * Arm's Mali driver has one viewport and crashes ("stack corruption detected") when it gets more, but the games' Vulkan
 * wrapper reports multiViewport on every GPU, so DirectX 11 games such as Alien: Isolation use six. The layer passes on the first.
 */
object GameViewportLayer {
    const val LIB = "liblodos_viewport.so"
    const val ENABLE = "WRAPPER_LODOS_ONE_VIEWPORT"

    external fun maxViewports(): Int

    fun needed(maxViewports: Int): Boolean = maxViewports == 1

    /** The library is copied out of the APK's folder, whose path changes with every update. False = not installed. */
    fun install(nativeLibDir: File, usrDir: File): Boolean = runCatching {
        val source = File(nativeLibDir, LIB)
        if (!source.isFile) return false
        val lib = File(usrDir, "lib/$LIB")
        replace(lib) { source.copyTo(it, overwrite = true) }
        val dir = File(usrDir, "share/vulkan/implicit_layer.d").apply { mkdirs() }
        replace(File(dir, "lodos_viewport.json")) { it.writeText(manifest(lib)) }
        true
    }.getOrDefault(false)

    private fun replace(target: File, write: (File) -> Unit) {
        val tmp = File("${target.path}.tmp")
        write(tmp)
        check(tmp.renameTo(target)) { "cannot replace ${target.name}" }
    }

    internal fun manifest(lib: File): String = """
        {
          "file_format_version": "1.0.0",
          "layer": {
            "name": "VK_LAYER_LODOS_viewport", "type": "GLOBAL", "library_path": "${lib.path}",
            "api_version": "1.3.0", "implementation_version": "1", "description": "One viewport for GPUs that have only one",
            "functions": {
              "vkGetInstanceProcAddr": "LodosViewport_GetInstanceProcAddr",
              "vkGetDeviceProcAddr": "LodosViewport_GetDeviceProcAddr"
            },
            "enable_environment": { "$ENABLE": "1" },
            "disable_environment": { "WRAPPER_LODOS_NO_VIEWPORT_LAYER": "1" }
          }
        }
    """.trimIndent()
}
