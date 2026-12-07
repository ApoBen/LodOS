package app.gamenative

object PluviaApp {
    @JvmStatic fun getDefaultScreenSize() = "1280x720"
    @JvmStatic fun getNativeDisplaySize() = "1280x720"
    @JvmStatic fun getDisplayHdrCapabilities(): android.view.Display.HdrCapabilities? = null
    @JvmStatic fun getAppContext() = android.app.Application()
    @JvmField val events = Events()
    class Events { fun emitJava(event: Any) = Unit }
}
