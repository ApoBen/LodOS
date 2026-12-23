// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.game

/** String-backed editor state so incomplete input can be represented before validation. */
data class GameProfileForm(
    val id: String = "",
    val fpsCap: String = "",
    val fgPreset: String = GameProfile.FG_OFF,
    val upscaleMode: String = GameProfile.UPSCALE_FSR,
    val sharpness: String = "",
    val frameGen: Boolean = false,
    val compatPresetId: String = "",
    val thermalAuto: Boolean = false,
    val autoFps: Boolean = false,
    val resolution: String = "",
    val dxvkVersion: String = "",
    val vulkanDriver: String = "",
) {
    fun toProfile(): Result<GameProfile> = runCatching {
        val cleanId = id.trim()
        require(cleanId.isNotEmpty()) { "Profile id is required" }
        val cap = fpsCap.trim().takeIf { it.isNotEmpty() }?.toIntOrNull()
        require(fpsCap.isBlank() || cap != null) { "FPS cap must be a whole number" }
        require(cap == null || cap == 0 || cap in 10..240) { "FPS cap must be 0 (unlimited) or between 10 and 240" }
        val sharp = sharpness.trim().takeIf { it.isNotEmpty() }?.toFloatOrNull()
        require(sharpness.isBlank() || (sharp != null && sharp.isFinite())) { "Sharpness must be a number" }
        require(sharp == null || sharp in 0.0f..2.0f) { "Sharpness must be between 0.0 and 2.0" }
        require(fgPreset in setOf(GameProfile.FG_OFF, GameProfile.FG_QUALITY, GameProfile.FG_BALANCED, GameProfile.FG_PERFORMANCE)) { "Unknown frame generation preset" }
        require(upscaleMode in setOf(GameProfile.UPSCALE_FSR, GameProfile.UPSCALE_BLIT)) { "Unknown upscale mode" }
        GameProfile(
            id = cleanId,
            fpsCap = cap,
            fgPreset = fgPreset,
            thermalAuto = thermalAuto,
            compatPresetId = compatPresetId.trim().ifEmpty { null },
            sharpness = sharp,
            upscaleMode = upscaleMode,
            frameGen = frameGen,
            autoFps = autoFps,
            resolution = resolution.ifBlank { null },
            dxvkVersion = dxvkVersion.ifBlank { null },
            vulkanDriver = vulkanDriver.ifBlank { null },
        )
    }

    companion object {
        fun fromProfile(p: GameProfile) = GameProfileForm(
            id = p.id,
            fpsCap = p.fpsCap?.toString().orEmpty(),
            fgPreset = p.fgPreset,
            upscaleMode = p.upscaleMode,
            sharpness = p.sharpness?.toString().orEmpty(),
            frameGen = p.frameGen,
            compatPresetId = p.compatPresetId.orEmpty(),
            thermalAuto = p.thermalAuto,
            autoFps = p.autoFps,
            resolution = p.resolution.orEmpty(),
            dxvkVersion = p.dxvkVersion.orEmpty(),
            vulkanDriver = p.vulkanDriver.orEmpty(),
        )
    }
}
