// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.setup

import android.content.Context
import android.util.Log
import java.io.File
import java.io.IOException
import kotlinx.coroutines.flow.MutableStateFlow
import kotlinx.coroutines.flow.StateFlow

/**
 * Download of the extra files Windows games need (Wine, FEX, graphics layers; docs/WINDOWS-GAMES-PACKAGE.md) into files/gn.
 * Pure part: [GameFilesInstaller]. The service [GameFilesService] runs it; [wanted] survives a kill, so it goes on by itself.
 */
object GameFiles {
    enum class Phase { IDLE, DOWNLOADING, WAITING, UNPACKING, DONE, FAILED }
    enum class Problem { UNAVAILABLE, DAMAGED, SPACE, OTHER }
    data class State(val phase: Phase = Phase.IDLE, val percent: Int = 0, val problem: Problem? = null)

    private const val TAG = "LodOS.GameFiles"
    private const val MANIFEST = "windows-games.json"
    val stateFlow = MutableStateFlow(State())
    val state: StateFlow<State> get() = stateFlow

    fun workDir(context: Context) = File(context.filesDir, "downloads/games")
    fun wanted(context: Context) = File(workDir(context), "wanted")

    data class Spec(val url: String, val sha256: String, val size: Long, val unpacked: Long) {
        val megabytes: Long get() = (size + 999_999) / 1_000_000
        /** Archive and unpacked tree exist together for a moment. */
        val neededBytes: Long get() = size + unpacked + unpacked / 20
    }

    fun parseSpec(json: String, allowLocal: Boolean = false): Spec {
        fun text(n: String) = requireNotNull(Regex("\"$n\"\\s*:\\s*\"([^\"]*)\"").find(json)?.groupValues?.get(1)) { "missing $n" }
        fun number(n: String) = requireNotNull(Regex("\"$n\"\\s*:\\s*(\\d+)").find(json)?.groupValues?.get(1)?.toLong()) { "missing $n" }
        val uri = java.net.URI(text("url"))
        require(uri.scheme.equals("https", true) || (allowLocal && uri.host == "127.0.0.1")) { "HTTPS only" }
        require(text("sha256").matches(Regex("[0-9a-fA-F]{64}"))) { "bad sha256" }
        return Spec(text("url"), text("sha256"), number("size"), number("unpacked"))
    }

    fun spec(context: Context): Spec {
        // Debug builds: a manifest in the app's files replaces the packaged one, to test an archive before it is published.
        val override = File(context.filesDir, MANIFEST).takeIf { org.lodos.app.BuildConfig.DEBUG && it.isFile }
        return parseSpec(override?.readText() ?: context.assets.open(MANIFEST).bufferedReader().use { it.readText() }, override != null)
    }

    /** Goes on with a download the user wanted and that was cut off (app killed, phone restarted). */
    fun resumeIfWanted(context: Context) {
        if (!wanted(context).exists()) return
        if (org.lodos.app.launcher.GameLaunchContract.isGameNativeBackendReady(context.filesDir)) { wanted(context).delete(); return }
        start(context)
    }

    fun start(context: Context) {
        wanted(context).apply { parentFile?.mkdirs() }.writeText("")
        runCatching { context.startForegroundService(android.content.Intent(context, GameFilesService::class.java)) }
            .onFailure { Log.w(TAG, "cannot start the download now: ${it.message}") }
    }
}

/** Download -> checksum -> unpack, with retries that keep what is already there. Blocking; no Android types, for JVM tests. */
class GameFilesInstaller(
    private val spec: GameFiles.Spec,
    private val workDir: File,
    private val target: File,
    extractor: RootfsExtractor,
    private val freeBytes: () -> Long,
    private val sleep: (Long) -> Unit = Thread::sleep,
    private val report: (GameFiles.State) -> Unit,
) {
    @Volatile private var cancelled = false
    private val repo = HttpRootfsRepo(workDir, target, RootfsSpec(spec.url, spec.sha256, "windows-games", spec.size), extractor,
        marker = MARKER, keep = "imagefs/home", readTimeoutMs = 20_000)

    fun cancel() { cancelled = true; repo.cancel() }

    fun run(): GameFiles.State {
        val end = runCatching { attempt() }.getOrElse {
            GameFiles.State(GameFiles.Phase.FAILED, 0, (it as? Failure)?.problem ?: GameFiles.Problem.OTHER)
        }
        report(end)
        return end
    }

    private class Failure(val problem: GameFiles.Problem) : Exception(problem.name)

    private fun attempt(): GameFiles.State {
        var percent = 0
        var waits = 0
        var damaged = 0
        val done = (File(workDir, "rootfs.part").length() + File(workDir, "rootfs.archive").length()).coerceAtMost(spec.size)
        if (freeBytes() < spec.neededBytes - done) throw Failure(GameFiles.Problem.SPACE)
        while (true) {
            if (cancelled) return GameFiles.State()
            report(GameFiles.State(GameFiles.Phase.DOWNLOADING, percent))
            // An archive that was complete when the app was killed needs no second download; the checksum decides.
            val archive = File(workDir, "rootfs.archive").takeIf { it.length() == spec.size }?.path
                ?: repo.download(spec.url) {
                    if (it != percent) { percent = it; waits = 0; report(GameFiles.State(GameFiles.Phase.DOWNLOADING, it)) }
                }.getOrElse { e ->
                    if (cancelled) return GameFiles.State()
                    if (Regex("HTTP 4\\d\\d").matches(e.message.orEmpty())) throw Failure(GameFiles.Problem.UNAVAILABLE)
                    if (freeBytes() < 1_000_000) throw Failure(GameFiles.Problem.SPACE)
                    report(GameFiles.State(GameFiles.Phase.WAITING, percent))
                    sleep((2_000L shl waits.coerceAtMost(4)).coerceAtMost(30_000)); waits++
                    null
                } ?: continue
            if (repo.verifySha256(archive, spec.sha256).isFailure) {
                File(archive).delete()
                percent = 0
                if (++damaged >= 2) throw Failure(GameFiles.Problem.DAMAGED)
                continue
            }
            if (cancelled) return GameFiles.State()
            report(GameFiles.State(GameFiles.Phase.UNPACKING, 100))
            repo.extract(archive) {}.getOrElse {
                throw Failure(if (freeBytes() < 50_000_000) GameFiles.Problem.SPACE else GameFiles.Problem.OTHER)
            }
            return GameFiles.State(GameFiles.Phase.DONE, 100)
        }
    }

    private companion object { const val MARKER = "imagefs/opt/wine" }
}
