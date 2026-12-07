package app.gamenative.display

object GameNativeDrm {
    const val E_NO_SESSION = -1
    @JvmStatic fun nativeRetargetSurface(surface: android.view.Surface, width: Int, height: Int) = E_NO_SESSION
    @JvmStatic fun nativeStart(name: String, surface: android.view.Surface, width: Int, height: Int) = E_NO_SESSION
    @JvmStatic fun nativeScanoutLayout(): String? = null
}
