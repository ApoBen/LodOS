package org.lodos.app.device

/** GPU settings and device binds needed by glibc processes inside the guest. */
data class GuestGpuPlan(
    val env: Map<String, String> = emptyMap(),
    val binds: List<String> = emptyList(),
    val reason: String? = null,
)

object GuestGpuEnv {
    const val KGSL_DEVICE = "/dev/kgsl-3d0"

    fun plan(gpuDriver: String?, kgslPresent: Boolean): GuestGpuPlan =
        if (gpuDriver == "turnip" && kgslPresent) {
            GuestGpuPlan(
                env = mapOf(
                    "VK_ICD_FILENAMES" to "/usr/share/vulkan/icd.d/lodos_freedreno_glibc.json",
                    "MESA_LOADER_DRIVER_OVERRIDE" to "zink",
                ),
                binds = listOf(KGSL_DEVICE),
            )
        } else if (gpuDriver == "turnip") {
            GuestGpuPlan(reason = "Turnip requested but $KGSL_DEVICE is unavailable; using the guest graphics bridge")
        } else {
            GuestGpuPlan()
        }
}
