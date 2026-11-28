// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.device

import java.io.File
import org.json.JSONObject

/** Creates the Android loader manifest for the Turnip library bundled in nativeLibraryDir. */
object TurnipIcd {
    // build/turnip/freedreno_icd.json produced by T131 advertises Vulkan 1.4.0.
    private const val API_VERSION = "1.4.0"

    fun icdJson(nativeLibDir: String): String = JSONObject()
        .put("file_format_version", "1.0.0")
        .put("ICD", JSONObject()
            .put("library_path", "${nativeLibDir.trimEnd('/')}/libvulkan_freedreno.so")
            .put("api_version", API_VERSION))
        .toString()

    fun write(filesDir: File, nativeLibDir: String): File {
        val manifest = File(filesDir, "icd/freedreno_icd.json")
        manifest.parentFile?.mkdirs()
        manifest.writeText(icdJson(nativeLibDir))
        return manifest
    }

    /** Host process variables; this must stay out of the guest's sanitized environment. */
    fun hostEnv(filesDir: String, gpuDriver: String?): Map<String, String> =
        if (gpuDriver == "turnip") mapOf("VK_ICD_FILENAMES" to "$filesDir/icd/freedreno_icd.json")
        else emptyMap()
}
