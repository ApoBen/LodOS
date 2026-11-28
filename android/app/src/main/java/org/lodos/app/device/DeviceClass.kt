// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.device

data class DeviceFacts(
    val smallestWidthDp: Int,
    val glRenderer: String?,
    val socModel: String?,
    val hardware: String?,
)

enum class FormFactor { PHONE, TABLET }
enum class Gpu { MALI, ADRENO, OTHER }

data class DeviceProfile(
    val formFactor: FormFactor,
    val gpu: Gpu,
    val ui: String,
    val gpuDriver: String,
)

object DeviceClass {
    fun classify(facts: DeviceFacts, uiOverride: String = "auto"): DeviceProfile {
        val socHardware = "${facts.socModel.orEmpty()} ${facts.hardware.orEmpty()}".lowercase()
        val gpuText = "${facts.glRenderer.orEmpty()} $socHardware".lowercase()
        val gpu = when {
            "mali" in gpuText -> Gpu.MALI
            "adreno" in gpuText -> Gpu.ADRENO
            Regex("\\b(qcom|sm8|kalama)\\w*\\b").containsMatchIn(socHardware) -> Gpu.ADRENO
            Regex("\\b(mt6|mt8|dimensity)\\w*\\b").containsMatchIn(socHardware) -> Gpu.MALI
            else -> Gpu.OTHER
        }
        val formFactor = if (facts.smallestWidthDp >= 600) FormFactor.TABLET else FormFactor.PHONE
        val detectedUi = if (formFactor == FormFactor.PHONE) "mobile" else "gnome"
        val ui = when (uiOverride.lowercase()) {
            "mobile" -> "mobile"
            "gnome" -> "gnome"
            else -> detectedUi
        }
        return DeviceProfile(formFactor, gpu, ui, when (gpu) {
            Gpu.MALI -> "panvk"
            Gpu.ADRENO -> "turnip"
            Gpu.OTHER -> "none"
        })
    }
}
