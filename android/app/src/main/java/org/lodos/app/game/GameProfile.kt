// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

import org.json.JSONObject

/** Per-game choices. [id] is matched against the executable basename and may contain glob wildcards. */
data class GameProfile(
    val id: String,
    /** null = not chosen, 0 = unlimited. */
    val fpsCap: Int? = null,
    val fgPreset: String = FG_OFF,
    val thermalAuto: Boolean = false,
    val compatPresetId: String? = null,
    val sharpness: Float? = null,
    val upscaleMode: String = UPSCALE_FSR,
    val frameGen: Boolean = false,
    val autoFps: Boolean = false,
    /** "1920x1080"; null = the default. */
    val resolution: String? = null,
    /** "async-1.10.3"; null = what suits the device. */
    val dxvkVersion: String? = null,
    /** "turnip" / "qualcomm"; null = automatic. */
    val vulkanDriver: String? = null,
) {
    init {
        require(fgPreset in setOf(FG_OFF, FG_QUALITY, FG_BALANCED, FG_PERFORMANCE)) { "Unknown frame generation preset: $fgPreset" }
        require(sharpness == null || (sharpness.isFinite() && sharpness in 0.0f..2.0f)) { "Sharpness must be between 0.0 and 2.0" }
        require(upscaleMode in setOf(UPSCALE_FSR, UPSCALE_BLIT)) { "Unknown upscale mode: $upscaleMode" }
    }

    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id)
        put("fpsCap", fpsCap ?: JSONObject.NULL)
        put("fgPreset", fgPreset)
        put("thermalAuto", thermalAuto)
        put("compatPresetId", compatPresetId ?: JSONObject.NULL)
        put("sharpness", sharpness ?: JSONObject.NULL)
        put("upscaleMode", upscaleMode)
        put("frameGen", frameGen)
        put("autoFps", autoFps)
        put("resolution", resolution ?: JSONObject.NULL)
        put("dxvkVersion", dxvkVersion ?: JSONObject.NULL)
        put("vulkanDriver", vulkanDriver ?: JSONObject.NULL)
    }

    companion object {
        const val FG_OFF = "off"
        const val FG_QUALITY = "quality"
        const val FG_BALANCED = "balanced"
        const val FG_PERFORMANCE = "performance"
        const val UPSCALE_FSR = "fsr"
        const val UPSCALE_BLIT = "blit"

        fun fromJson(json: JSONObject): GameProfile = GameProfile(
            id = json.getString("id"),
            fpsCap = if (json.isNull("fpsCap")) null else json.getInt("fpsCap"),
            fgPreset = json.optString("fgPreset", FG_OFF),
            thermalAuto = json.optBoolean("thermalAuto", false),
            compatPresetId = if (json.isNull("compatPresetId")) null else json.getString("compatPresetId"),
            sharpness = if (json.isNull("sharpness")) null else json.getDouble("sharpness").toFloat(),
            upscaleMode = json.optString("upscaleMode", UPSCALE_FSR),
            frameGen = json.optBoolean("frameGen", false),
            autoFps = json.optBoolean("autoFps", false),
            resolution = if (json.isNull("resolution")) null else json.getString("resolution"),
            dxvkVersion = if (json.isNull("dxvkVersion")) null else json.getString("dxvkVersion"),
            vulkanDriver = if (json.isNull("vulkanDriver")) null else json.getString("vulkanDriver"),
        )

        val DEFAULT = GameProfile(id = "*")
    }
}
