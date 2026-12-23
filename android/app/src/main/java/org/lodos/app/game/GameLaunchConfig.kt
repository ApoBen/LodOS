// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import java.io.File
import org.json.JSONObject

/** Per-game launch configuration understood by GameActivity + vendored GameNative runtime. */
data class GameLaunchConfig(
    val width: Int = 1280,
    val height: Int = 720,
    val mangohud: Boolean = true,
    val fpsCap: Int = 0,
    val upscaleMode: String = GameProfile.UPSCALE_BLIT,
    val graphicsDriver: String = "Wrapper-gamenative",
    /** Without DXVK a DirectX 11 program crashed at its first frame (phone, 2026-12-22): on unless switched off. */
    val dxvkVersion: String = "2.6.1-gplasync",
    /** [GameVulkanDriver] choice; "" = automatic. */
    val vulkanDriver: String = "",
    val vkd3dVersion: String = "none",
    val videoMemorySize: String = "0",
    val gpuName: String = "Device",
    val wineVersion: String = "proton-11.0-2-arm64ec-13",
    val emulator: String = "FEXCore",
    val fexcorePreset: String = "INTERMEDIATE",
    val box64Preset: String = "PERFORMANCE",
    val cpuList: String = "",
    val showControls: Boolean? = null,
    val controlsProfileId: Int = 0,
    /** True when the profile named fexcorePreset; the Unity rule below then leaves it alone. */
    val fexcorePresetExplicit: Boolean = false,
) {
    val resolution: String get() = "${width}x${height}"

    fun dxvkConfigString(): String {
        val parts = mutableListOf(
            "version=${if (dxvkVersion == "none") "2.6.1-gplasync" else dxvkVersion}",
            "framerate=$fpsCap",
            "maxDeviceMemory=$videoMemorySize",
            "vkd3dVersion=${if (vkd3dVersion == "none") "2.14.1" else vkd3dVersion}",
            "vkd3dLevel=12_1",
        )
        if (dxvkVersion.contains("async")) {
            parts.add("async=1")
            parts.add("asyncCache=1")
        }
        return parts.joinToString(",")
    }

    /**
     * Unity Mono games (<name>_Data/Managed next to the exe) hit FEX multiblock JIT bugs (T679: Blasphemous
     * NullRef after the title screen); like Winlator's "Stability (Unity Games)" preset, run them on STABILITY.
     */
    fun withEngineDefaults(exe: File?): GameLaunchConfig {
        if (fexcorePresetExplicit || exe == null) return this
        val unityMono = exe.parentFile?.listFiles()?.any { it.isDirectory && it.name.endsWith("_Data") && File(it, "Managed").isDirectory } == true
        return if (unityMono) copy(fexcorePreset = "STABILITY") else this
    }

    fun appliedLogLines(): List<String> = listOf(
        "APPLY resolution=$resolution",
        "APPLY mangohud=$mangohud",
        "APPLY fpsCap=$fpsCap",
        "APPLY upscaleMode=$upscaleMode",
        "APPLY graphicsDriver=$graphicsDriver",
        "APPLY dxvkVersion=$dxvkVersion",
        "APPLY vulkanDriver=${vulkanDriver.ifEmpty { "auto" }}",
        "APPLY vkd3dVersion=$vkd3dVersion",
        "APPLY videoMemorySize=$videoMemorySize",
        "APPLY gpuName=$gpuName",
        "APPLY wineVersion=$wineVersion",
        "APPLY emulator=$emulator",
        "APPLY fexcorePreset=$fexcorePreset",
        "APPLY box64Preset=$box64Preset",
        "APPLY cpuList=${cpuList.ifEmpty { "all" }}",
        "APPLY controlsProfileId=$controlsProfileId",
    )

    companion object {
        fun parse(profileJson: String?): GameLaunchConfig {
            if (profileJson.isNullOrBlank()) return GameLaunchConfig()
            val obj = runCatching { JSONObject(profileJson) }.getOrNull() ?: return GameLaunchConfig()
            val (w, h) = parseResolution(obj.optString("resolution", "1280x720"))
            val upscale = obj.optString("upscaleMode", GameProfile.UPSCALE_BLIT).lowercase()
                .takeIf { it == GameProfile.UPSCALE_FSR || it == GameProfile.UPSCALE_BLIT }
                ?: GameProfile.UPSCALE_BLIT
            val showControls = if (obj.has("showControls") && !obj.isNull("showControls")) {
                obj.optBoolean("showControls", true)
            } else null
            return GameLaunchConfig(
                width = w,
                height = h,
                mangohud = obj.optBoolean("mangohud", true),
                fpsCap = obj.optInt("fpsCap", 0).coerceAtLeast(0),
                upscaleMode = upscale,
                graphicsDriver = obj.optString("graphicsDriver", "Wrapper-gamenative").ifBlank { "Wrapper-gamenative" },
                dxvkVersion = obj.optString("dxvkVersion").takeUnless { it.isBlank() || it == GameScreenSettings.AUTO } ?: "2.6.1-gplasync",
                vulkanDriver = obj.optString("vulkanDriver").takeIf { it in GameVulkanDriver.CHOICES }.orEmpty(),
                vkd3dVersion = obj.optString("vkd3dVersion", "none").ifBlank { "none" },
                videoMemorySize = obj.optString("videoMemorySize", "0").ifBlank { "0" },
                gpuName = obj.optString("gpuName", "Device").ifBlank { "Device" },
                wineVersion = obj.optString("wineVersion", "proton-11.0-2-arm64ec-13").ifBlank { "proton-11.0-2-arm64ec-13" },
                emulator = obj.optString("emulator", "FEXCore").ifBlank { "FEXCore" },
                fexcorePreset = obj.optString("fexcorePreset").takeIf { it.isNotBlank() && it != "AUTO" } ?: "INTERMEDIATE",
                box64Preset = obj.optString("box64Preset", "PERFORMANCE").ifBlank { "PERFORMANCE" },
                cpuList = obj.optString("cpuList", "").trim(),
                showControls = showControls,
                controlsProfileId = obj.optInt("controlsProfileId", 0).coerceIn(0, 5),
                fexcorePresetExplicit = obj.optString("fexcorePreset").let { it.isNotBlank() && it != "AUTO" },
            )
        }

        private fun parseResolution(raw: String): Pair<Int, Int> {
            val parts = raw.trim().lowercase().split('x')
            if (parts.size != 2) return 1280 to 720
            val w = parts[0].toIntOrNull()?.takeIf { it in 320..3840 } ?: return 1280 to 720
            val h = parts[1].toIntOrNull()?.takeIf { it in 240..3840 } ?: return 1280 to 720
            return w to h
        }
    }
}
