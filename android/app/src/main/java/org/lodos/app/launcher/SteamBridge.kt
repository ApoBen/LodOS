// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.launcher

import org.json.JSONArray
import org.json.JSONObject

/** Backend seam so command dispatch / JSON shape is JVM-testable without SteamService. */
interface SteamBackend {
    data class Game(
        val appId: Int,
        val name: String,
        val capsuleUrl: String = "",
        val heroUrl: String = "",
        val headerUrl: String = "",
        val installed: Boolean = false,
        val exe: String = "",
        val sizeBytes: Long = 0L,
        val lastPlayed: Long = 0L,
    )
    fun loggedIn(): Boolean
    fun owned(): List<Game>
    fun installed(): List<Game>
    fun exeOf(appId: Int): String
    fun dirOf(appId: Int): String
    fun dirSize(appId: Int): Long
    fun installSize(appId: Int): Long
    fun freeBytes(appId: Int): Long
    fun startInstall(appId: Int, verify: Boolean = false): String?
    fun progress(appId: Int): Pair<Float, Boolean>?
    fun downloadError(appId: Int): String? = null
    fun personaName(): String = ""
    fun avatarUrl(): String = ""
    fun friendsCount(): Int = 0
    fun openLogin(): String? = null
    fun logOut() {}
}

/** Handles `{"cmd":...}` socket requests; always returns a JSON object with "ok". */
class SteamBridge(private val b: SteamBackend) {
    fun handle(req: JSONObject): JSONObject = try {
        when (val cmd = req.optString("cmd")) {
            "steam-status" -> {
                val logged = b.loggedIn()
                ok().put("logged_in", logged)
                    .put("owned", if (logged) b.owned().size else 0)
                    .put("installed", b.installed().size)
                    .put("persona_name", if (logged) b.personaName() else "")
                    .put("avatar_url", if (logged) b.avatarUrl() else "")
            }
            "list-steam" -> ok().put("games", JSONArray().also { arr ->
                b.installed().forEach { g ->
                    arr.put(JSONObject().put("appid", g.appId).put("name", g.name).put("exe", b.exeOf(g.appId))
                        .put("dir", b.dirOf(g.appId)).put("size", b.dirSize(g.appId)).put("installed", true)
                        .put("capsule_url", g.capsuleUrl).put("hero_url", g.heroUrl).put("header_url", g.headerUrl))
                }
            })
            "list-steam-owned" -> {
                if (!b.loggedIn()) {
                    err("not logged in")
                } else {
                    ok().put("games", JSONArray().also { arr ->
                        b.owned().forEach { g ->
                            arr.put(JSONObject()
                                .put("appid", g.appId)
                                .put("name", g.name)
                                .put("capsule_url", g.capsuleUrl)
                                .put("hero_url", g.heroUrl)
                                .put("header_url", g.headerUrl)
                                .put("installed", g.installed)
                                .put("exe", g.exe)
                                .put("last_played", g.lastPlayed))
                        }
                    })
                }
            }
            "steam-app-info" -> appInfo(req.optInt("appid", -1))
            "steam-install" -> install(req.optInt("appid", -1), req.optBoolean("verify", false))
            "steam-progress" -> {
                val appId = req.optInt("appid", -1)
                if (appId <= 0) {
                    err("bad appid")
                } else {
                    val p = b.progress(appId)
                    if (p == null) err(b.downloadError(appId) ?: "no download") else ok().put("progress", p.first.toDouble()).put("done", p.second)
                }
            }
            "steam-login" -> b.openLogin()?.let { err(it) } ?: ok()
            "steam-logout" -> { b.logOut(); ok() }
            "steam-friends" -> if (!b.loggedIn()) err("not logged in") else ok().put("count", b.friendsCount())
            else -> err("unknown cmd: $cmd")
        }
    } catch (t: Throwable) {
        err(t.message ?: "internal error")
    }

    private fun appInfo(appId: Int): JSONObject {
        if (appId <= 0) return err("bad appid")
        val exe = b.exeOf(appId)
        val installed = exe.isNotEmpty() || (b.installed().any { it.appId == appId })
        val installBytes = b.installSize(appId)
        val dirBytes = if (installed) b.dirSize(appId) else 0L
        val p = b.progress(appId)
        return ok()
            .put("appid", appId)
            .put("installed", installed)
            .put("exe", exe)
            .put("dir", b.dirOf(appId))
            .put("size", if (installed && dirBytes > 0) dirBytes else installBytes)
            .put("install_size", installBytes)
            .put("progress", p?.first?.toDouble() ?: (if (installed) 1.0 else 0.0))
            .put("done", p?.second ?: installed)
            .put("error", b.downloadError(appId) ?: "")
    }

    private fun install(appId: Int, verify: Boolean): JSONObject {
        if (appId <= 0) return err("bad appid")
        if (!b.loggedIn()) return err("not logged in")
        val need = b.installSize(appId)
        val free = b.freeBytes(appId)
        if (need > 0 && free > 0 && free < need + need / 10) return err("not enough space: need $need free $free")
        if (need > 0 && free <= 0) return ok().put("warning", "unknown free space")
        return b.startInstall(appId, verify)?.let { err(it) } ?: ok()
    }

    private fun ok() = JSONObject().put("ok", true)
    private fun err(m: String) = JSONObject().put("ok", false).put("error", m)
}
