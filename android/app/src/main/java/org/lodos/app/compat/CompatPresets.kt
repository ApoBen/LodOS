// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.compat

import org.json.JSONException
import org.json.JSONObject

data class Preset(
    val id: String,
    val name: String,
    val box64: Map<String, String>,
    val wine: Map<String, String>,
    val dxvk: Map<String, String>,
    val notes: String,
    /** Wine runtime: "box64-wow64" (default) or "hangover-arm64ec". */
    val runtime: String = CompatPresets.RUNTIME_BOX64,
) {
    /** Wrapper selection is metadata and must be handled by the launcher. */
    val wrapper: String get() = dxvk["wrapper"].orEmpty()
    val dxvkEnvironment: Map<String, String> get() = dxvk.filterKeys { it != "wrapper" }
}

class CompatPresets private constructor(private val presetsById: Map<String, Preset>) {
    val presets: List<Preset> get() = presetsById.values.toList()

    fun preset(id: String): Preset = presetsById[id]
        ?: throw IllegalArgumentException("Unknown compatibility preset: $id")

    fun envFor(presetId: String, overrides: Map<String, String>): Map<String, String> {
        val preset = preset(presetId)
        return buildMap {
            when (preset.runtime) {
                RUNTIME_HANGOVER -> {
                    // Hangover (FEX) ignores BOX64_* settings; provide its defaults.
                    preset.box64.filterKeys { !it.startsWith("BOX64_") }.let { putAll(it) }
                    put("HODLL64", "libarm64ecfex.dll")
                    put("WINEDEBUG", "-all")
                }
                else -> putAll(preset.box64)
            }
            putAll(preset.wine)
            putAll(overrides)
        }.filterValues { it.isNotEmpty() }
    }

    companion object {
        const val RUNTIME_BOX64 = "box64-wow64"
        const val RUNTIME_HANGOVER = "hangover-arm64ec"
        private val ALLOWED_RUNTIMES = setOf(RUNTIME_BOX64, RUNTIME_HANGOVER)

        /** Hangover debs install wine here in the trixie guest (docs/research/S4-wine-prebuilt.md). */
        const val HANGOVER_WINE = "/usr/bin/wine"
        /** Kron4ek Wine 11.22 amd64-wow64 extracted here, run under guest box64 (S4 fallback recipe). */
        const val BOX64_WINE = "/opt/wine-x86_64/bin/wine64"

        /** Command prefix that runs a Windows executable with [runtime]. Constants only, no I/O. */
        fun launcherFor(runtime: String): List<String> = when (runtime) {
            RUNTIME_HANGOVER -> listOf(HANGOVER_WINE)
            RUNTIME_BOX64 -> listOf("box64", BOX64_WINE)
            else -> throw IllegalArgumentException("Unknown runtime: $runtime")
        }

        fun parse(json: String): CompatPresets {
            try {
                val root = JSONObject(json)
                val version = root.optInt("version", -1)
                require(version == 1) { "Unsupported compatibility presets version: $version (expected 1)" }
                val array = root.getJSONArray("presets")
                val parsed = LinkedHashMap<String, Preset>()
                for (i in 0 until array.length()) {
                    val item = array.getJSONObject(i)
                    val id = item.getString("id")
                    val runtime = if (item.has("runtime")) item.getString("runtime") else RUNTIME_BOX64
                    require(runtime in ALLOWED_RUNTIMES) {
                        "Unknown runtime for compatibility preset $id: $runtime"
                    }
                    val preset = Preset(
                        id = id,
                        name = item.getString("name"),
                        box64 = item.stringMap("box64"),
                        wine = item.stringMap("wine"),
                        dxvk = item.stringMap("dxvk"),
                        notes = item.getString("notes"),
                        runtime = runtime,
                    )
                    require(parsed.put(id, preset) == null) { "Duplicate compatibility preset id: $id" }
                }
                return CompatPresets(parsed)
            } catch (e: JSONException) {
                throw IllegalArgumentException("Invalid compatibility presets JSON: ${e.message}", e)
            }
        }

        private fun JSONObject.stringMap(key: String): Map<String, String> {
            val obj = getJSONObject(key)
            return buildMap {
                val keys = obj.keys()
                while (keys.hasNext()) {
                    val name = keys.next()
                    put(name, obj.getString(name))
                }
            }
        }
    }
}
