package app.gamenative.neuralscale

object NeuralscaleSettings {
    const val BACKEND_DEFAULT = "off"
    const val SYNC_DEFAULT = "off"
    const val SHARPNESS_DEFAULT = 0
    const val SPOOF_DEFAULT = "off"
    const val POWER_DEFAULT = "off"
    @JvmStatic fun enabled(container: com.winlator.container.Container) = false
    @JvmStatic fun apply(container: com.winlator.container.Container, root: java.io.File, env: com.winlator.core.envvars.EnvVars, version: String) = Unit
}
