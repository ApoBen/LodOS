// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.device

/** GPU settings and device binds needed by glibc processes inside the guest. */
data class GuestGpuPlan(
    val env: Map<String, String> = emptyMap(),
    val binds: List<String> = emptyList(),
    val reason: String? = null,
)

object GuestGpuEnv {
    const val KGSL_DEVICE = "/dev/kgsl-3d0"
    const val MALI_DEVICE = "/dev/mali0"
    const val TURNIP_GUEST_LIB = "/usr/lib/aarch64-linux-gnu/lodos/libvulkan_freedreno.so"
    const val TURNIP_GUEST_ICD = "/usr/share/vulkan/icd.d/lodos_freedreno_glibc.json"
    const val PANVK_GUEST_DIR = "/opt/lodos-gpu/panvk"
    const val PANVK_ICD_JSON = "panfrost_icd.aarch64.json"
    const val PANVK_LIB = "libvulkan_panfrost.so"

    /**
     * Pure plan builder (no android imports). Presence flags are probed by the caller.
     * [panvkDir] is the host path of `<filesDir>/gpu/panvk`; it is bound to [PANVK_GUEST_DIR].
     */
    fun plan(
        gpuDriver: String?,
        kgslPresent: Boolean,
        maliPresent: Boolean = false,
        panvkDir: String? = null,
        panvkIcdPresent: Boolean = false,
        panvkLibPresent: Boolean = false,
        turnipPresent: Boolean = false,
    ): GuestGpuPlan =
        if (gpuDriver == "turnip" && kgslPresent && !turnipPresent) {
            GuestGpuPlan(reason = "Turnip not installed (need $TURNIP_GUEST_LIB and $TURNIP_GUEST_ICD in the rootfs); using the guest graphics bridge")
        } else if (gpuDriver == "turnip" && kgslPresent) {
            GuestGpuPlan(
                env = mapOf(
                    "VK_ICD_FILENAMES" to TURNIP_GUEST_ICD,
                    "MESA_LOADER_DRIVER_OVERRIDE" to "zink",
                ),
                binds = listOf(KGSL_DEVICE),
            )
        } else if (gpuDriver == "turnip") {
            GuestGpuPlan(reason = "Turnip requested but $KGSL_DEVICE is unavailable; using the guest graphics bridge")
        } else if (gpuDriver == "panvk") {
            panvkPlan(maliPresent, panvkDir, panvkIcdPresent, panvkLibPresent)
        } else {
            GuestGpuPlan()
        }

    private fun panvkPlan(
        maliPresent: Boolean,
        panvkDir: String?,
        panvkIcdPresent: Boolean,
        panvkLibPresent: Boolean,
    ): GuestGpuPlan = when {
        !maliPresent ->
            GuestGpuPlan(reason = "PanVK requested but $MALI_DEVICE is unavailable; using the guest graphics bridge")
        panvkDir == null || !panvkIcdPresent || !panvkLibPresent ->
            GuestGpuPlan(reason = "PanVK driver not installed (need $PANVK_ICD_JSON and $PANVK_LIB in <filesDir>/gpu/panvk); using the guest graphics bridge")
        else -> GuestGpuPlan(
            env = mapOf(
                "VK_ICD_FILENAMES" to "$PANVK_GUEST_DIR/$PANVK_ICD_JSON",
                "MESA_LOADER_DRIVER_OVERRIDE" to "zink",
                // kbase SAME_VA CRC init faults on Mali-G720 CSF; disable CRC checksums.
                "PANVK_DEBUG" to "no_crc",
                // hide "panvk is not a conformant Vulkan implementation" spam in every terminal/app
                "MESA_VK_IGNORE_CONFORMANCE_WARNING" to "1",
            ),
            binds = listOf(MALI_DEVICE, "$panvkDir:$PANVK_GUEST_DIR"),
        )
    }
}
