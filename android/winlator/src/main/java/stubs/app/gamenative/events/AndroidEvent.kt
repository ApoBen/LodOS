package app.gamenative.events

sealed class AndroidEvent { data class SetBootingSplashText(val text: String) : AndroidEvent() }
