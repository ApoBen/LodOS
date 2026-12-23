// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File
import org.json.JSONArray
import org.json.JSONObject
import org.lodos.app.compat.CompatPresets
import org.lodos.app.game.GameLaunchPlan
import org.lodos.app.game.GameLaunchRequest
import org.lodos.app.game.GameProfileStore
import org.lodos.app.guest.GuestIdentity
import org.lodos.app.guest.GuestLaunch
import org.lodos.app.guest.GuestPaths
import org.lodos.app.guest.GuestSpec
import org.lodos.app.guest.GuestRunner
import org.lodos.app.lite.LiteProfile

/** Pure description of the steps, guest spec, and game.json payload for a direct game session. */
data class GameSessionPlan(
    val steps: List<DesktopLaunchPlan.Step>,
    val spec: GuestSpec,
    val request: GameLaunchRequest,
    val launchPlan: GameLaunchPlan,
    val gameJsonFile: File,
    val gameJson: String,
)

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
        const val GUEST_WAYLAND_DISPLAY = "$GUEST_DISPLAY_DIR/$SOCKET_NAME"
        const val SOCKET_TIMEOUT_MS = 10_000L
        const val SESSION_CLIENT = "session"
        const val GAME_CLIENT = "game"
        const val AHB_WSI_SOCKET_NAME = "ahb-wsi.sock"
        const val GUEST_AHB_WSI_SOCKET = "$GUEST_DISPLAY_DIR/$AHB_WSI_SOCKET_NAME"
        const val DESKTOP_TARGET = "lodos-phosh.target"
        const val GAME_TARGET = "lodos-game.target"
        const val GAME_JSON_NAME = "game.json"
        const val GUEST_GAME_JSON = "${GuestLaunch.GUEST_RUN}/$GAME_JSON_NAME"

        private val FG_PRESETS = setOf("quality", "balanced", "performance")
        private val DESKTOP_COMPOSITOR_ENV_KEYS = setOf(
            "WLR_BACKENDS",
            "WLR_NO_HARDWARE_CURSORS",
            "WLR_RENDERER",
            "WLR_RENDERER_ALLOW_SOFTWARE",
            "LODOS_WLR_NODRM",
        )

        private fun buildPaths(
            filesDir: String,
            nativeLibDir: String,
            sdcardGrant: String?,
            tmpDir: String,
        ): Pair<GuestPaths, File> {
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
            return paths to displayDir
        }

        private fun baseSettingsEnv(
            fgPreset: String,
            fgSharpness: Float,
            deviceEnv: Map<String, String>,
            zeroCopy: Boolean,
        ): LinkedHashMap<String, String> {
            val settingsEnv = linkedMapOf<String, String>()
            if (fgPreset in FG_PRESETS) {
                settingsEnv["LODOS_FG"] = "1"
                settingsEnv["LODOS_FG_PRESET"] = fgPreset
                settingsEnv["LODOS_FG_SHARPNESS"] = fgSharpness.coerceIn(0f, 1f).toString()
            }
            settingsEnv["LODOS_AHB_WSI_SOCK"] = GUEST_AHB_WSI_SOCKET
            if (!zeroCopy) {
                settingsEnv["LODOS_ZERO_COPY"] = "0"
            }
            settingsEnv.putAll(deviceEnv)
            return settingsEnv
        }

        private fun sessionBinds(
            displayDir: File,
            filesDir: String,
            audioSocket: String?,
            extraBinds: List<Pair<String, String>>,
        ): List<Pair<String, String>> = listOfNotNull(
            audioSocket?.let { it to GuestLaunch.GUEST_AUDIO_SOCKET },
            File(displayDir, SOCKET_NAME).absolutePath to GUEST_WAYLAND_DISPLAY,
            File(displayDir, AHB_WSI_SOCKET_NAME).absolutePath to GUEST_AHB_WSI_SOCKET,
            File(filesDir, "gpu/wlr-lodos/lib").takeIf { it.isDirectory }
                ?.let { it.absolutePath to "/opt/wlr-lodos/lib" },
        ) + extraBinds

        private fun buildSteps(
            filesDir: String,
            displayDir: File,
            client: String,
            spec: GuestSpec,
        ): List<Step> = listOf(
            Step.InstallSystemdShim(File(filesDir, "rootfs")),
            Step.EnsureRunDir(displayDir),
            Step.StartDisplayActivity(client),
            Step.WaitForSocket(File(displayDir, SOCKET_NAME), SOCKET_TIMEOUT_MS),
            Step.StartGuest(spec),
        )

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
            zeroCopy: Boolean = true,
            prootFastFstat: Boolean = true,
            fastRunner: Boolean = true,
        ): DesktopLaunchPlan {
            val (paths, displayDir) = buildPaths(filesDir, nativeLibDir, sdcardGrant, tmpDir)
            val settingsEnv = baseSettingsEnv(fgPreset, fgSharpness, deviceEnv, zeroCopy)
            // T382: PanVK phone sessions use pixman for the SHM copy path; Plan B accelerates
            // GTK clients via zink/PanVK sw-WSI. Turnip tablets use GLES2/zink with patched wlroots.
            val patchedWlroots = File(filesDir, "gpu/wlr-lodos/lib").isDirectory
            val mesaLodos = File(filesDir, "rootfs/opt/mesa-lodos/lib/libEGL.so.1").isFile
            val rendererEnv = if (patchedWlroots && zeroCopy) buildMap {
                put("WLR_RENDERER", "gles2")
                put("WLR_RENDERER_ALLOW_SOFTWARE", "1")
                // Direct scanout would forward client wl_shm buffers to the host, bypassing AHB.
                put("WLR_SCENE_DISABLE_DIRECT_SCANOUT", "1")
                put("GALLIUM_DRIVER", "zink")
                put("EGL_PLATFORM", "wayland")
                put("LODOS_WLR_NODRM", "1")
                if (mesaLodos) {
                    // Mesa 26.2+ disables zink msrtss on PanVK (25.0.7 allocates 31x shadow MSAA images).
                    put("LIBGL_KOPPER_DRI2", "1")
                    put("LIBGL_DRIVERS_PATH", "/opt/mesa-lodos/lib")
                    put("LD_LIBRARY_PATH", "/opt/wlr-lodos/lib:/opt/mesa-lodos/lib:/usr/lib/aarch64-linux-gnu")
                } else {
                    put("LD_LIBRARY_PATH", "/opt/wlr-lodos/lib:/usr/lib/aarch64-linux-gnu")
                }
            } else mapOf("WLR_RENDERER" to "pixman")
            val spec = GuestSpec(
                paths = paths,
                lite = lite,
                settingsEnv = settingsEnv,
                extraBinds = sessionBinds(displayDir, filesDir, audioSocket, extraBinds),
                extraEnv = mapOf(
                    "WLR_BACKENDS" to "wayland",
                    "WLR_NO_HARDWARE_CURSORS" to "1",
                    // phoc presents into host AHB slots (0003); it falls back to wl_shm by itself
                    "LODOS_WLR_AHB" to if (zeroCopy) "1" else "0",
                    // the rotate button turns the Android window, not the picture inside it (wlroots patch 0009)
                    "LODOS_WL_HOST_ROTATES" to "1",
                ) + rendererEnv + extraEnvOverride,
                waylandDisplay = GUEST_WAYLAND_DISPLAY,
                lodosInit = true,
                prootFastFstat = prootFastFstat,
                identity = GuestIdentity.LODOS,
                runner = if (fastRunner) GuestRunner.TAWCROOT else GuestRunner.PROOT,
                lodosInitArgs = listOf(
                    "--target=$DESKTOP_TARGET",
                    "--log=/tmp/lodos-desk/init.log",
                    "--stop-timeout-ms=3000",
                ),
            )
            return DesktopLaunchPlan(buildSteps(filesDir, displayDir, SESSION_CLIENT, spec))
        }

        /** Build a direct game session plan targeting [GAME_TARGET] without desktop compositor env vars. */
        fun createGame(
            request: GameLaunchRequest,
            filesDir: String,
            nativeLibDir: String,
            profiles: GameProfileStore? = null,
            fgPreset: String = "off",
            fgSharpness: Float = 0.2f,
            sdcardGrant: String? = null,
            tmpDir: String = "$filesDir/cache/proot-tmp",
            audioSocket: String? = null,
            deviceEnv: Map<String, String> = emptyMap(),
            extraBinds: List<Pair<String, String>> = emptyList(),
            extraEnvOverride: Map<String, String> = emptyMap(),
            compatPresets: CompatPresets? = null,
            vulkanOk: Boolean = false,
            zeroCopy: Boolean = false,
            prootFastFstat: Boolean = true,
            launchPlan: GameLaunchPlan? = null,
        ): GameSessionPlan {
            val (paths, displayDir) = buildPaths(filesDir, nativeLibDir, sdcardGrant, tmpDir)
            val filteredDeviceEnv = deviceEnv.filterKeys { it !in DESKTOP_COMPOSITOR_ENV_KEYS }
            val settingsEnv = baseSettingsEnv(fgPreset, fgSharpness, filteredDeviceEnv, zeroCopy)
            val filteredOverrides = extraEnvOverride.filterKeys { it !in DESKTOP_COMPOSITOR_ENV_KEYS }
            val explicitOverrides = linkedMapOf<String, String>().apply {
                put("WAYLAND_DISPLAY", GUEST_WAYLAND_DISPLAY)
                putAll(filteredOverrides)
            }
            val resolvedPlan = launchPlan ?: request.resolve(
                profiles = profiles,
                globalSettingsEnv = settingsEnv,
                compatPresets = compatPresets,
                explicitOverrides = explicitOverrides,
                vulkanOk = vulkanOk,
            )
            val gameEnv = linkedMapOf<String, String>().apply {
                putAll(settingsEnv)
                putAll(resolvedPlan.env.filterKeys { it !in DESKTOP_COMPOSITOR_ENV_KEYS })
                putAll(explicitOverrides)
            }
            val finalLaunchPlan = resolvedPlan.copy(env = gameEnv.toMap())
            val spec = GuestSpec(
                paths = paths,
                lite = null,
                settingsEnv = settingsEnv,
                extraBinds = sessionBinds(displayDir, filesDir, audioSocket, extraBinds),
                extraEnv = finalLaunchPlan.env,
                waylandDisplay = GUEST_WAYLAND_DISPLAY,
                lodosInit = true,
                prootFastFstat = prootFastFstat,
                identity = GuestIdentity.LODOS,
                lodosInitArgs = listOf(
                    "--target=$GAME_TARGET",
                    "--log=/tmp/lodos-game/init.log",
                    "--stop-timeout-ms=3000",
                ),
            )
            val gameJsonFile = File(paths.runDir, GAME_JSON_NAME)
            val gameJson = serializeGameJson(request, finalLaunchPlan.command, finalLaunchPlan.env)
            return GameSessionPlan(
                steps = buildSteps(filesDir, displayDir, GAME_CLIENT, spec),
                spec = spec,
                request = request,
                launchPlan = finalLaunchPlan,
                gameJsonFile = gameJsonFile,
                gameJson = gameJson,
            )
        }

        /** Serialize game launch descriptor for guest `lodos-game-run` via org.json. */
        fun serializeGameJson(
            request: GameLaunchRequest,
            command: List<String>,
            env: Map<String, String>,
        ): String {
            val argsJson = JSONArray().apply { request.args.forEach { put(it) } }
            val commandJson = JSONArray().apply { command.forEach { put(it) } }
            val envJson = JSONObject().apply { env.forEach { (k, v) -> put(k, v) } }
            return JSONObject().apply {
                put("exe", request.exe)
                put("args", argsJson)
                put("name", request.name)
                put("command", commandJson)
                put("env", envJson)
            }.toString()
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
