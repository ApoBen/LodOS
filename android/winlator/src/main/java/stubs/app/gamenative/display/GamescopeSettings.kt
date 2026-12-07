package app.gamenative.display

object GamescopeSettings {
    const val OUTPUT_RESOLUTION_DEFAULT = "Default"
    const val OUTPUT_RESOLUTION_OFF = "Off"
    const val GUEST_GL_DEFAULT = "Default"
    const val GUEST_GL_KOPPER = "Kopper"
    const val EXTRA_GUEST_GL = "gamescope_guest_gl"
    const val EXTRA_RESHADE = "gamescope_reshade"
    @JvmStatic fun scanoutSize(container: com.winlator.container.Container): IntArray? = null
    @JvmStatic fun scalerArg(container: com.winlator.container.Container): String? = null
    @JvmStatic fun outputGeometryArg(container: com.winlator.container.Container): String? = null
}
