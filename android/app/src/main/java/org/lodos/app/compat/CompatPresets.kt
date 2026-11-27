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
            putAll(preset.box64)
            putAll(preset.wine)
            putAll(overrides)
        }.filterValues { it.isNotEmpty() }
    }

    companion object {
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
                    val preset = Preset(
                        id = id,
                        name = item.getString("name"),
                        box64 = item.stringMap("box64"),
                        wine = item.stringMap("wine"),
                        dxvk = item.stringMap("dxvk"),
                        notes = item.getString("notes"),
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
