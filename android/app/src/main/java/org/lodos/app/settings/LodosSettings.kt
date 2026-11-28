package org.lodos.app.settings

import android.content.Context

data class LodosSettings(
    val liteMode: String = LITE_AUTO,
    val fgPreset: String = FG_OFF,
    val fgSharpness: Float = 0.2f,
    val uiMode: String = UI_AUTO,
) {
    companion object {
        const val LITE_AUTO = "auto"
        const val LITE_ON = "on"
        const val LITE_OFF = "off"
        const val FG_OFF = "off"
        const val FG_QUALITY = "quality"
        const val FG_BALANCED = "balanced"
        const val FG_PERFORMANCE = "performance"
        const val UI_AUTO = "auto"
    }
}

/** SharedPreferences persistence for the user facing graphics and performance settings. */
class LodosSettingsStore(context: Context) {
    private val prefs = context.getSharedPreferences("lodos_settings", Context.MODE_PRIVATE)

    fun read() = LodosSettings(
        liteMode = prefs.getString(KEY_LITE, LodosSettings.LITE_AUTO) ?: LodosSettings.LITE_AUTO,
        fgPreset = prefs.getString(KEY_PRESET, LodosSettings.FG_OFF) ?: LodosSettings.FG_OFF,
        fgSharpness = prefs.getFloat(KEY_SHARPNESS, 0.2f).coerceIn(0f, 1f),
        uiMode = prefs.getString(KEY_UI, LodosSettings.UI_AUTO) ?: LodosSettings.UI_AUTO,
    )

    fun write(settings: LodosSettings) {
        prefs.edit()
            .putString(KEY_LITE, settings.liteMode)
            .putString(KEY_PRESET, settings.fgPreset)
            .putFloat(KEY_SHARPNESS, settings.fgSharpness.coerceIn(0f, 1f))
            .putString(KEY_UI, settings.uiMode)
            .apply()
    }

    private companion object {
        const val KEY_LITE = "lite_mode"
        const val KEY_PRESET = "fg_preset"
        const val KEY_SHARPNESS = "fg_sharpness"
        const val KEY_UI = "ui_mode"
    }
}

