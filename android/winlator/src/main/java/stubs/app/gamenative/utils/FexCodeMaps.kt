package app.gamenative.utils

object FexCodeMaps {
    @JvmStatic fun captureEnabled(context: android.content.Context, contents: com.winlator.contents.ContentsManager, container: com.winlator.container.Container) = false
    @JvmStatic fun indirectBranchesEnabled() = false
    @JvmStatic fun extensionsEnabled() = 0
    @JvmStatic fun captureOptions(): Map<String, String> = emptyMap()
}
