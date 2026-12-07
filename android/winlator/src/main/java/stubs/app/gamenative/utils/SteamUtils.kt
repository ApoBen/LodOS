package app.gamenative.utils

object SteamUtils {
    @JvmStatic fun steamLanguageForAppLocale(locale: java.util.Locale = java.util.Locale.getDefault()): String = locale.language
    fun substituteSteamIdPlaceholders(path: String): String = path

    fun fetchDirect3DMajor(steamAppId: Int, callback: (Int) -> Unit) = callback(-1)
}
