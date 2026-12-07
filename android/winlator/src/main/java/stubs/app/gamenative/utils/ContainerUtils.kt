package app.gamenative.utils

object ContainerUtils { @JvmStatic fun extractGameIdFromContainerId(id: String): Int = id.toIntOrNull() ?: 0 }
