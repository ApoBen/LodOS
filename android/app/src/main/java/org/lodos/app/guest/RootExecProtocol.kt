// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.guest

import java.nio.charset.StandardCharsets
import org.json.JSONArray
import org.json.JSONException
import org.json.JSONObject

/**
 * Trust-boundary validation and framing for `/run/lodos/root-exec.sock`.
 * Pure Kotlin (no Android deps) so JVM unit tests exercise the exact parser.
 */
object RootExecProtocol {
    const val SOCKET_NAME = "root-exec.sock"
    const val PROTOCOL_VERSION = 1
    const val MAX_REQUEST_BYTES = 65_536
    const val MAX_CONTROL_BYTES = 1_024
    const val MAX_ARGS = 1_024
    const val MAX_ARG_BYTES = 32_768
    const val MAX_ENV_COUNT = 64
    const val MAX_ENV_VALUE_BYTES = 4_096
    const val MAX_CWD_BYTES = 4_096

    val ENV_WHITELIST: Set<String> = setOf(
        "TERM", "COLORTERM",
        "LANG", "LC_ALL", "LC_CTYPE", "LC_MESSAGES", "TZ",
        "DEBIAN_FRONTEND", "DEBCONF_NONINTERACTIVE_SEEN", "APT_LISTCHANGES_FRONTEND",
        "http_proxy", "https_proxy", "ftp_proxy", "no_proxy",
        "HTTP_PROXY", "HTTPS_PROXY", "FTP_PROXY", "NO_PROXY",
        "DISPLAY", "WAYLAND_DISPLAY", "XDG_RUNTIME_DIR", "DBUS_SESSION_BUS_ADDRESS",
        "COLUMNS", "LINES",
        "EDITOR", "VISUAL", "PAGER",
    )

    val ALLOWED_SIGNALS: Set<Int> = setOf(
        1,  // SIGHUP
        2,  // SIGINT
        3,  // SIGQUIT
        15, // SIGTERM
        28, // SIGWINCH
    )

    private val ALLOWED_REQUEST_KEYS = setOf("v", "argv", "cwd", "env")
    private val ALLOWED_SIGNAL_KEYS = setOf("v", "sig")

    data class ExecRequest(
        val argv: List<String>,
        val cwd: String,
        val env: Map<String, String>,
    )

    sealed class ParseResult {
        data class Ok(val request: ExecRequest) : ParseResult()
        data class Error(val reason: String) : ParseResult()
    }

    sealed class SignalResult {
        data class Ok(val sig: Int) : SignalResult()
        data class Error(val reason: String) : SignalResult()
    }

    fun parseRequest(line: String): ParseResult {
        if (line.toByteArray(StandardCharsets.UTF_8).size > MAX_REQUEST_BYTES) {
            return ParseResult.Error("request exceeds $MAX_REQUEST_BYTES bytes")
        }
        val root = try {
            JSONObject(line)
        } catch (e: JSONException) {
            return ParseResult.Error("invalid json: ${e.message}")
        }
        val topKeys = root.keys()
        while (topKeys.hasNext()) {
            val k = topKeys.next()
            if (k !in ALLOWED_REQUEST_KEYS) {
                return ParseResult.Error("unknown field: $k")
            }
        }
        val ver = root.opt("v")
        if (ver !is Int || ver != PROTOCOL_VERSION) {
            return ParseResult.Error("unsupported protocol version")
        }

        val rawArgv = root.opt("argv") as? JSONArray
            ?: return ParseResult.Error("missing or invalid argv")
        if (rawArgv.length() == 0 || rawArgv.length() > MAX_ARGS) {
            return ParseResult.Error("invalid argv length: ${rawArgv.length()}")
        }
        val argv = ArrayList<String>(rawArgv.length())
        var totalArgBytes = 0
        for (i in 0 until rawArgv.length()) {
            val item = rawArgv.opt(i) as? String
                ?: return ParseResult.Error("argv[$i] is not a string")
            if ('\u0000' in item) {
                return ParseResult.Error("argv[$i] contains NUL byte")
            }
            if (i == 0 && item.isEmpty()) {
                return ParseResult.Error("argv[0] is empty")
            }
            totalArgBytes += item.toByteArray(StandardCharsets.UTF_8).size
            if (totalArgBytes > MAX_ARG_BYTES) {
                return ParseResult.Error("argv exceeds $MAX_ARG_BYTES bytes")
            }
            argv.add(item)
        }

        val cwd = root.opt("cwd") as? String
            ?: return ParseResult.Error("missing or invalid cwd")
        if (!isValidCwd(cwd)) {
            return ParseResult.Error("invalid cwd")
        }

        val envMap = linkedMapOf<String, String>()
        if (root.has("env")) {
            val envObj = root.opt("env") as? JSONObject
                ?: return ParseResult.Error("env must be an object")
            if (envObj.length() > MAX_ENV_COUNT) {
                return ParseResult.Error("too many env entries")
            }
            val envKeys = envObj.keys()
            while (envKeys.hasNext()) {
                val k = envKeys.next()
                if (k !in ENV_WHITELIST) {
                    return ParseResult.Error("env key not whitelisted: $k")
                }
                val v = envObj.opt(k) as? String
                    ?: return ParseResult.Error("env value for $k is not a string")
                if ('\u0000' in v) {
                    return ParseResult.Error("env value for $k contains NUL byte")
                }
                if (v.toByteArray(StandardCharsets.UTF_8).size > MAX_ENV_VALUE_BYTES) {
                    return ParseResult.Error("env value for $k exceeds $MAX_ENV_VALUE_BYTES bytes")
                }
                envMap[k] = v
            }
        }

        return ParseResult.Ok(ExecRequest(argv = argv, cwd = cwd, env = envMap))
    }

    fun isValidCwd(cwd: String): Boolean {
        if (cwd.isEmpty() || !cwd.startsWith("/") || '\u0000' in cwd) return false
        if (cwd.toByteArray(StandardCharsets.UTF_8).size > MAX_CWD_BYTES) return false
        return cwd.split('/').none { it == "." || it == ".." }
    }

    fun parseSignal(line: String): SignalResult {
        if (line.toByteArray(StandardCharsets.UTF_8).size > MAX_CONTROL_BYTES) {
            return SignalResult.Error("control message exceeds $MAX_CONTROL_BYTES bytes")
        }
        val root = try {
            JSONObject(line)
        } catch (e: JSONException) {
            return SignalResult.Error("invalid json: ${e.message}")
        }
        val keys = root.keys()
        while (keys.hasNext()) {
            val k = keys.next()
            if (k !in ALLOWED_SIGNAL_KEYS) {
                return SignalResult.Error("unknown control field: $k")
            }
        }
        val ver = root.opt("v")
        if (ver !is Int || ver != PROTOCOL_VERSION) {
            return SignalResult.Error("unsupported control protocol version")
        }
        val sig = root.opt("sig")
        if (sig !is Int || sig !in ALLOWED_SIGNALS) {
            return SignalResult.Error("disallowed signal: $sig")
        }
        return SignalResult.Ok(sig)
    }

    fun formatExit(code: Int, error: String? = null): String {
        val obj = JSONObject()
            .put("type", "exit")
            .put("code", code)
        if (!error.isNullOrEmpty()) obj.put("error", error)
        return obj.toString() + "\n"
    }

    /** Audit log line: logs cwd, argv, and env key names only (never env values). */
    fun formatAuditLog(req: ExecRequest): String {
        val keys = req.env.keys.sorted().joinToString(",")
        return "exec cwd=${req.cwd} argv=${req.argv.joinToString(" ")} envKeys=[$keys]"
    }
}
