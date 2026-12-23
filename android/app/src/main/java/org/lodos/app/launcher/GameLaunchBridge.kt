// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.launcher

import java.io.File
import org.json.JSONException
import org.json.JSONObject

/** Trust-boundary validation and parsing for guest -> host game launch requests. */
object GameLaunchBridge {
    const val SOCKET_NAME = "game-launch.sock"
    const val TAG = "LodOS.GameBridge"

    data class BridgeRequest(
        val source: String,
        val exe: String,
        val name: String,
        val args: List<String>,
        val profileJson: String,
        val env: Map<String, String>,
        val steamAppId: Int = 0,
    )

    sealed class ParseResult {
        data class Ok(val request: BridgeRequest) : ParseResult()
        data class Error(val reason: String) : ParseResult()
    }

    fun defaultAllowedPrefixes(filesDir: File, packageName: String): List<String> {
        val canonicalFiles = runCatching { filesDir.canonicalPath }.getOrDefault(filesDir.absolutePath)
        return listOf(
            "/sdcard/",
            "/storage/emulated/",
            canonicalFiles.trimEnd('/') + "/",
            "/data/user/0/$packageName/files/",
            "/data/data/$packageName/files/",
            // Steam games; both spellings, because /data/user/0 resolves to /data/data in the app
            "/data/user/0/$packageName/Steam/",
            "/data/data/$packageName/Steam/",
        )
    }

    fun isAllowedExePath(exe: String, allowedPrefixes: List<String>): Boolean {
        if (exe.isBlank() || '\u0000' in exe || !exe.startsWith("/") || exe.endsWith("/")) return false
        val segments = exe.split('/')
        if (segments.any { it == ".." || it == "." }) return false
        val base = segments.lastOrNull().orEmpty()
        if (base.isEmpty()) return false
        return allowedPrefixes.any { prefix -> exe.startsWith(prefix) }
    }

    fun parseAndValidate(
        line: String,
        allowedPrefixes: List<String>,
        existsCheck: (String) -> Boolean = { true },
    ): ParseResult {
        val root = try {
            JSONObject(line)
        } catch (e: JSONException) {
            return ParseResult.Error("invalid json: ${e.message}")
        }
        val source = root.optString("source", "unknown").trim().ifEmpty { "unknown" }
        val rawExe = root.optString("exe", "").trim()
        if (!isAllowedExePath(rawExe, allowedPrefixes)) {
            return ParseResult.Error("exe path rejected by trust boundary")
        }
        if (!existsCheck(rawExe)) {
            return ParseResult.Error("executable not found: $rawExe")
        }
        val argsList = mutableListOf<String>()
        val argsArr = root.optJSONArray("args")
        if (argsArr != null) {
            for (i in 0 until argsArr.length()) {
                val arg = argsArr.optString(i, "")
                if ('\u0000' in arg) return ParseResult.Error("argument contains NUL byte")
                argsList.add(arg)
            }
        }
        val rawName = root.optString("name", "").trim()
        if ('\u0000' in rawName) return ParseResult.Error("name contains NUL byte")
        val name = rawName.ifEmpty { rawExe.substringAfterLast('/') }

        val profileObj = root.optJSONObject("profile") ?: JSONObject()
        val envMap = linkedMapOf<String, String>()
        val envObj = root.optJSONObject("env")
        if (envObj != null) {
            val keys = envObj.keys()
            while (keys.hasNext()) {
                val k = keys.next()
                val v = envObj.optString(k, "")
                if ('\u0000' !in k && '\u0000' !in v && v.isNotEmpty()) {
                    envMap[k] = v
                }
            }
        }
        return ParseResult.Ok(
            BridgeRequest(
                source = source,
                exe = rawExe,
                name = name,
                args = argsList,
                profileJson = profileObj.toString(),
                env = envMap,
                steamAppId = root.optInt("steam_appid", 0).coerceAtLeast(0),
            )
        )
    }
}
