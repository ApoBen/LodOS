// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File
import org.lodos.app.guest.GuestLaunch
import org.lodos.app.guest.GuestPaths
import org.lodos.app.guest.GuestSpec
import org.lodos.app.lite.LiteProfile

/** Pure description of the steps needed to attach a guest desktop to the Android display. */
data class DesktopLaunchPlan(val steps: List<Step>) {
    sealed class Step {
        /** Stage guest helpers (systemd1 shim) before any session process needs them. */
        data class InstallSystemdShim(val rootfs: File) : Step()
        data class EnsureRunDir(val directory: File) : Step()
        data class StartDisplayActivity(val client: String) : Step()
        data class WaitForSocket(val socket: File, val timeoutMs: Long) : Step()
        data class StartGuest(val spec: GuestSpec) : Step()
    }

    companion object {
        const val SOCKET_NAME = "wayland-0"
        const val DISPLAY_DIR_NAME = "display"
        const val GUEST_DISPLAY_DIR = "/run/lodos-host"
        const val SOCKET_TIMEOUT_MS = 10_000L
        const val SESSION_CLIENT = "session"
        const val AHB_WSI_SOCKET_NAME = "ahb-wsi.sock"
        const val GUEST_AHB_WSI_SOCKET = "$GUEST_DISPLAY_DIR/$AHB_WSI_SOCKET_NAME"

        fun create(
            filesDir: String,
            nativeLibDir: String,
            lite: LiteProfile?,
            fgPreset: String,
            fgSharpness: Float = 0.2f,
            sdcardGrant: String? = null,
            tmpDir: String = "$filesDir/cache/proot-tmp",
            audioSocket: String? = null,
            deviceEnv: Map<String, String> = emptyMap(),
            extraBinds: List<Pair<String, String>> = emptyList(),
            extraEnvOverride: Map<String, String> = emptyMap(),
            zeroCopy: Boolean = false,
        ): DesktopLaunchPlan {
            val runDir = File(filesDir, "run")
            val displayDir = File(filesDir, DISPLAY_DIR_NAME)
            val paths = GuestPaths(
                nativeLibDir = nativeLibDir,
                filesDir = filesDir,
                rootfsDir = File(filesDir, "rootfs").absolutePath,
                runDir = runDir.absolutePath,
                tmpDir = tmpDir,
                sdcard = sdcardGrant,
            )
            val settingsEnv = linkedMapOf<String, String>()
            if (fgPreset in setOf("quality", "balanced", "performance")) {
                settingsEnv["LODOS_FG"] = "1"
                settingsEnv["LODOS_FG_PRESET"] = fgPreset
                settingsEnv["LODOS_FG_SHARPNESS"] = fgSharpness.coerceIn(0f, 1f).toString()
            }
            settingsEnv["LODOS_AHB_WSI_SOCK"] = GUEST_AHB_WSI_SOCKET
            if (!zeroCopy) {
                settingsEnv["LODOS_ZERO_COPY"] = "0"
            }
            settingsEnv.putAll(deviceEnv)
            // T280: Adreno/Turnip tablets render phoc with GLES2/zink over the glibc Turnip ICD.
            // The phone (no PanVK installed) keeps the pixman path. The patched wlroots in
            // /opt/wlr-lodos adds the nested no-DRM GLES2 output used by the tablet.
            val turnipGpu = deviceEnv["LODOS_GPU_DRIVER"] == "turnip" &&
                File(filesDir, "rootfs/opt/wlr-lodos/lib").isDirectory
            val rendererEnv = if (turnipGpu) mapOf(
                "WLR_RENDERER" to "gles2",
                "WLR_RENDERER_ALLOW_SOFTWARE" to "1",
                "GALLIUM_DRIVER" to "zink",
                "EGL_PLATFORM" to "surfaceless",
                "LODOS_WLR_NODRM" to "1",
                "LD_LIBRARY_PATH" to "/opt/wlr-lodos/lib:/usr/lib/aarch64-linux-gnu",
            ) else mapOf("WLR_RENDERER" to "pixman")
            val spec = GuestSpec(
                paths = paths,
                lite = lite,
                settingsEnv = settingsEnv,
                extraBinds = listOfNotNull(
                    (audioSocket?.let { it to GuestLaunch.GUEST_AUDIO_SOCKET }),
                    (File(displayDir, SOCKET_NAME).absolutePath to "$GUEST_DISPLAY_DIR/$SOCKET_NAME"),
                    (File(displayDir, AHB_WSI_SOCKET_NAME).absolutePath to GUEST_AHB_WSI_SOCKET),
                ) + extraBinds,
                extraEnv = mapOf(
                    "WLR_BACKENDS" to "wayland",
                    "WLR_NO_HARDWARE_CURSORS" to "1",
                ) + rendererEnv + extraEnvOverride,
                waylandDisplay = "$GUEST_DISPLAY_DIR/$SOCKET_NAME",
                lodosInit = true,
                lodosInitArgs = listOf(
                    "--target=lodos-phosh.target",
                    "--log=/tmp/lodos-desk/init.log",
                    "--stop-timeout-ms=3000",
                ),
            )
            return DesktopLaunchPlan(listOf(
                Step.InstallSystemdShim(File(filesDir, "rootfs")),
                Step.EnsureRunDir(displayDir),
                Step.StartDisplayActivity(SESSION_CLIENT),
                Step.WaitForSocket(File(displayDir, SOCKET_NAME), SOCKET_TIMEOUT_MS),
                Step.StartGuest(spec),
            ))
        }

        /** Waits for the native display server to create its socket; timeout is reported to the caller. */
        fun awaitSocket(socket: File, timeoutMs: Long, pollIntervalMs: Long = 50L): Boolean {
            val deadline = System.currentTimeMillis() + timeoutMs
            while (!socket.exists() && System.currentTimeMillis() < deadline) {
                Thread.sleep(pollIntervalMs.coerceAtLeast(1L))
            }
            return socket.exists()
        }
    }
}
