package app.gamenative.display

object GameNativeDrm {
    const val E_NO_SESSION = -1
    @JvmStatic fun nativeSetLsfgConfig(enabled: Boolean, multiplier: Int, flow: Int, perf: Boolean, fps: Int, fifo: Int, dll: String) = Unit
    @JvmStatic fun nativeRetargetSurface(surface: android.view.Surface, width: Int, height: Int) = E_NO_SESSION
    @JvmStatic fun nativeStart(name: String, surface: android.view.Surface, width: Int, height: Int) = E_NO_SESSION
    @JvmStatic fun nativeScanoutLayout(): String? = null
}
