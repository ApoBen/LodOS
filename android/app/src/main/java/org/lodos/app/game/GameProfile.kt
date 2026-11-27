package org.lodos.app.game

import org.json.JSONObject

/** Per-game choices. [id] is matched against the executable basename and may contain glob wildcards. */
data class GameProfile(
    val id: String,
    val fpsCap: Int? = null,
    val fgPreset: String = FG_OFF,
    val thermalAuto: Boolean = false,
    val compatPresetId: String? = null,
) {
    init {
        require(fgPreset in setOf(FG_OFF, FG_QUALITY, FG_BALANCED, FG_PERFORMANCE)) { "Unknown frame generation preset: $fgPreset" }
    }

    fun toJson(): JSONObject = JSONObject().apply {
        put("id", id)
        put("fpsCap", fpsCap ?: JSONObject.NULL)
        put("fgPreset", fgPreset)
        put("thermalAuto", thermalAuto)
        put("compatPresetId", compatPresetId ?: JSONObject.NULL)
    }

    companion object {
        const val FG_OFF = "off"
        const val FG_QUALITY = "quality"
        const val FG_BALANCED = "balanced"
        const val FG_PERFORMANCE = "performance"

        fun fromJson(json: JSONObject): GameProfile = GameProfile(
            id = json.getString("id"),
            fpsCap = if (json.isNull("fpsCap")) null else json.getInt("fpsCap"),
            fgPreset = json.optString("fgPreset", FG_OFF),
            thermalAuto = json.optBoolean("thermalAuto", false),
            compatPresetId = if (json.isNull("compatPresetId")) null else json.getString("compatPresetId"),
        )

        val DEFAULT = GameProfile(id = "*")
    }
}
