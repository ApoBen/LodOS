// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File
import java.util.concurrent.TimeUnit

/** Stops a guest runner ([outer] = proot or tawcroot) together with the processes below it. */
class GuestTree(private val outer: Process) {
    private data class Proc(val pid: Int, val parent: Int, val startTime: String, val name: String)

    // Process.pid() needs a newer API level; both Android and the JVM print it.
    private val pid: Int = Regex("pid=(\\d+)").find(outer.toString())?.groupValues?.get(1)?.toInt() ?: -1
    private var seen: Set<Proc> = emptySet()

    /** Asks the guest to shut down (SIGTERM to lodos-init, or to the command that proot runs). */
    fun terminate() {
        seen = descendants()
        val traced = seen.filter { it.parent == pid }
        if (outerName().contains("proot") && traced.isNotEmpty()) signal(15, traced) else outer.destroy()
    }

    /**
     * Ends a setup command (shell, apt, dpkg): SIGTERM to all of it, because a shell does not pass the signal on, then
     * SIGKILL after [timeoutMs]. Blocking.
     */
    fun stopAll(timeoutMs: Long) {
        seen = descendants()
        signal(15, seen)
        if (seen.isEmpty()) outer.destroy()
        if (!outer.waitFor(timeoutMs, TimeUnit.MILLISECONDS)) kill()
    }

    /** SIGKILL to the runner and to everything that was or is below it. */
    fun kill() {
        val all = seen + descendants()
        outer.destroyForcibly()
        val alive = processes().associateBy { it.pid }
        // same start time: a number that was reused by another process is left alone
        signal(9, all.filter { alive[it.pid]?.startTime == it.startTime })
    }

    private fun outerName() = processes().firstOrNull { it.pid == pid }?.name.orEmpty()

    private fun descendants(): Set<Proc> {
        if (pid <= 0) return emptySet()
        val children = processes().groupBy { it.parent }
        val out = linkedSetOf<Proc>()
        val queue = ArrayDeque(children[pid].orEmpty())
        while (queue.isNotEmpty()) {
            val p = queue.removeFirst()
            if (out.add(p)) queue += children[p.pid].orEmpty()
        }
        return out
    }

    private fun processes(): List<Proc> = File("/proc").listFiles().orEmpty().mapNotNull { dir ->
        val id = dir.name.toIntOrNull() ?: return@mapNotNull null
        val stat = runCatching { File(dir, "stat").readText() }.getOrNull() ?: return@mapNotNull null
        // pid (name, may hold spaces and brackets) state ppid ... field 22 = start time
        val rest = stat.substringAfterLast(") ").split(' ')
        Proc(id, rest[1].toInt(), rest[19], stat.substringAfter('(').substringBeforeLast(')'))
    }

    private fun signal(number: Int, targets: Collection<Proc>) {
        if (targets.isEmpty()) return
        runCatching {
            ProcessBuilder(listOf("kill", "-$number") + targets.map { it.pid.toString() })
                .redirectErrorStream(true).start().waitFor(2, TimeUnit.SECONDS)
        }
    }
}
