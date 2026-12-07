// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.launcher

import org.json.JSONArray
import org.json.JSONObject

/** Backend seam so command dispatch / JSON shape is JVM-testable without SteamService. */
interface SteamBackend {
    data class Game(val appId: Int, val name: String)
    fun loggedIn(): Boolean
    fun owned(): List<Game>
    fun installed(): List<Game>
    fun exeOf(appId: Int): String
    fun dirOf(appId: Int): String
    fun dirSize(appId: Int): Long
    fun installSize(appId: Int): Long
    fun freeBytes(appId: Int): Long
    fun startInstall(appId: Int): String?
    fun progress(appId: Int): Pair<Float, Boolean>?
}

/** Handles `{"cmd":...}` socket requests; always returns a JSON object with "ok". */
class SteamBridge(private val b: SteamBackend) {
    fun handle(req: JSONObject): JSONObject = try {
        when (val cmd = req.optString("cmd")) {
            "steam-status" -> ok().put("logged_in", b.loggedIn()).put("owned", b.owned().size).put("installed", b.installed().size)
            "list-steam" -> ok().put("games", JSONArray().also { arr ->
                b.installed().forEach { g ->
                    arr.put(JSONObject().put("appid", g.appId).put("name", g.name).put("exe", b.exeOf(g.appId))
                        .put("dir", b.dirOf(g.appId)).put("size", b.dirSize(g.appId)).put("installed", true))
                }
            })
            "list-steam-owned" -> ok().put("games", JSONArray().also { arr ->
                b.owned().take(500).forEach { arr.put(JSONObject().put("appid", it.appId).put("name", it.name)) }
            })
            "steam-install" -> install(req.optInt("appid", -1))
            "steam-progress" -> {
                val p = b.progress(req.optInt("appid", -1))
                if (p == null) err("no download") else ok().put("progress", p.first.toDouble()).put("done", p.second)
            }
            else -> err("unknown cmd: $cmd")
        }
    } catch (t: Throwable) {
        err(t.message ?: "internal error")
    }

    private fun install(appId: Int): JSONObject {
        if (appId <= 0) return err("bad appid")
        if (!b.loggedIn()) return err("not logged in")
        val need = b.installSize(appId)
        val free = b.freeBytes(appId)
        if (need > 0 && free < need + need / 10) return err("not enough space: need $need free $free")
        return b.startInstall(appId)?.let { err(it) } ?: ok()
    }

    private fun ok() = JSONObject().put("ok", true)
    private fun err(m: String) = JSONObject().put("ok", false).put("error", m)
}
