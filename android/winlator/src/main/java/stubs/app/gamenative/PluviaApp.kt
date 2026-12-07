package app.gamenative

object PluviaApp {
    @JvmStatic fun getDefaultScreenSize() = "1280x720"
    @JvmStatic fun getNativeDisplaySize() = "1280x720"
    @JvmStatic fun getDisplayHdrCapabilities(): android.view.Display.HdrCapabilities? = null
    @JvmField var application: android.app.Application? = null
    @JvmStatic fun getAppContext(): android.app.Application = application!!
    @JvmField val events = app.gamenative.events.EventDispatcher()
    @JvmField var xEnvironment: com.winlator.xenvironment.XEnvironment? = null
}
