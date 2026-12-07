package app.gamenative.utils

object LsfgVkManager {
    @JvmStatic fun isSupported(container: com.winlator.container.Container) = false
    @JvmStatic fun ensureRuntimeInstalled(context: android.content.Context, container: com.winlator.container.Container) = Unit
    @JvmStatic fun writeConfig(container: com.winlator.container.Container) = Unit
    @JvmStatic fun disableLayer(container: com.winlator.container.Container) = Unit
    @JvmStatic fun isArmed(container: com.winlator.container.Container) = false
    @JvmStatic fun applyLaunchEnv(container: com.winlator.container.Container, env: com.winlator.core.envvars.EnvVars) = Unit
    @JvmStatic fun prepareNativeCache(context: android.content.Context, container: com.winlator.container.Container) = Unit
}
