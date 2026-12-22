// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.setup

import java.io.File
import java.net.InetAddress
import java.net.ServerSocket
import java.security.MessageDigest
import java.util.concurrent.atomic.AtomicInteger
import org.junit.After
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test
import org.lodos.app.setup.GameFiles.Phase
import org.lodos.app.setup.GameFiles.Problem

class GameFilesTest {
    private val data = ByteArray(300_000) { (it * 31 % 251).toByte() }
    private val dir = java.nio.file.Files.createTempDirectory("gamefiles").toFile()
    private val states = mutableListOf<GameFiles.State>()
    private val ranges = java.util.Collections.synchronizedList(mutableListOf<Long>())
    private var server: ServerSocket? = null

    @After fun close() { server?.close(); dir.deleteRecursively() }

    /** Every connection sends at most [cut] bytes, then breaks. */
    private fun serve(bytes: ByteArray = data, cut: Int = Int.MAX_VALUE, status: Int = 200): String {
        val s = ServerSocket(0, 50, InetAddress.getByName("127.0.0.1")).also { server = it }
        Thread {
            while (!s.isClosed) runCatching {
                s.accept().use { c ->
                    val head = generateSequence { c.getInputStream().readLineAscii() }.takeWhile { it.isNotEmpty() }.toList()
                    val from = head.firstOrNull { it.startsWith("Range:") }?.substringAfter("bytes=")?.substringBefore('-')?.toInt() ?: 0
                    ranges += from.toLong()
                    val out = c.getOutputStream()
                    if (status != 200) { out.write("HTTP/1.1 $status No\r\nContent-Length: 0\r\nConnection: close\r\n\r\n".toByteArray()); return@use }
                    out.write(("HTTP/1.1 ${if (from > 0) "206 Partial" else "200 OK"}\r\nContent-Length: ${bytes.size - from}\r\n" +
                        (if (from > 0) "Content-Range: bytes $from-${bytes.size - 1}/${bytes.size}\r\n" else "") + "Connection: close\r\n\r\n").toByteArray())
                    out.write(bytes, from, minOf(cut, bytes.size - from)); out.flush()
                }
            }
        }.apply { isDaemon = true }.start()
        return "http://127.0.0.1:${s.localPort}/x.tar.zst"
    }

    private fun java.io.InputStream.readLineAscii(): String? {
        val b = StringBuilder()
        while (true) { val c = read(); if (c < 0) return null; if (c == '\n'.code) return b.toString().trimEnd('\r'); b.append(c.toChar()) }
    }

    private fun sha(b: ByteArray) = MessageDigest.getInstance("SHA-256").digest(b).joinToString("") { "%02x".format(it) }
    private val unpack = RootfsExtractor { archive, dest ->
        File(dest, "imagefs/opt/wine/bin").mkdirs(); File(dest, "imagefs/home/xuser").mkdirs()
        File(dest, "size").writeText(archive.length().toString())
    }
    private fun installer(url: String, sha: String = sha(data), free: Long = Long.MAX_VALUE, extract: RootfsExtractor = unpack) =
        GameFilesInstaller(GameFiles.Spec(url, sha, data.size.toLong(), 1_000_000), File(dir, "work"), File(dir, "gn"), extract, { free }, { }, { states += it })

    @Test fun brokenConnectionsGoOnWhereTheyStopped() {
        val end = installer(serve(cut = 90_000)).run()
        assertEquals(Phase.DONE, end.phase)
        assertEquals("300000", File(dir, "gn/size").readText())
        assertEquals(listOf(0L, 90_000L, 180_000L, 270_000L), ranges.toList())
        assertTrue(states.any { it.phase == Phase.WAITING })
        assertFalse(File(dir, "work/rootfs.archive").exists())
    }

    @Test fun percentNeverFallsAfterACut() {
        installer(serve(cut = 50_000)).run()
        val p = states.filter { it.phase == Phase.DOWNLOADING }.map { it.percent }
        assertEquals(p.sorted(), p)
    }

    @Test fun aNewRunUsesWhatAnEarlierRunLeft() {
        File(dir, "work").mkdirs()
        File(dir, "work/rootfs.part").writeBytes(data.copyOf(200_000))
        val url = serve()
        File(dir, "work/rootfs.part.meta").writeText("$url\n${sha(data)}")
        assertEquals(Phase.DONE, installer(url).run().phase)
        assertEquals(listOf(200_000L), ranges.toList())
    }

    @Test fun wrongContentIsNeverUnpacked() {
        val unpacked = AtomicInteger()
        val end = installer(serve(), sha = "0".repeat(64), extract = { _, _ -> unpacked.incrementAndGet() }).run()
        assertEquals(Problem.DAMAGED, end.problem)
        assertEquals(0, unpacked.get())
        assertEquals(2, ranges.size)
        assertFalse(File(dir, "gn").exists())
    }

    @Test fun missingFileOnTheServerIsToldNotRetriedForever() {
        assertEquals(Problem.UNAVAILABLE, installer(serve(status = 404)).run().problem)
        assertEquals(1, ranges.size)
    }

    @Test fun noSpaceIsToldBeforeTheDownload() {
        assertEquals(Problem.SPACE, installer(serve(), free = 1_000).run().problem)
        assertEquals(0, ranges.size)
    }

    @Test fun savedGamesOfTheOldTreeStay() {
        File(dir, "gn/imagefs/home/xuser-1").mkdirs(); File(dir, "gn/imagefs/home/xuser-1/save").writeText("mine")
        assertEquals(Phase.DONE, installer(serve()).run().phase)
        assertEquals("mine", File(dir, "gn/imagefs/home/xuser-1/save").readText())
        assertFalse(File(dir, "gn.keep").exists())
    }

    @Test fun savedGamesSurviveAKillWhileTheTreesAreSwapped() {
        // state after: old home set aside, old tree deleted, new tree complete, not yet renamed
        File(dir, "gn.keep/xuser-1").mkdirs(); File(dir, "gn.keep/xuser-1/save").writeText("mine")
        File(dir, "gn.tmp/imagefs/opt/wine/bin").mkdirs(); File(dir, "gn.tmp/.lodos-complete").writeText(sha(data))
        assertEquals(Phase.DONE, installer(serve(), extract = { _, _ -> error("already unpacked") }).run().phase)
        assertEquals("mine", File(dir, "gn/imagefs/home/xuser-1/save").readText())
    }

    @Test fun cancelStopsAndKeepsThePart() {
        lateinit var i: GameFilesInstaller
        i = GameFilesInstaller(GameFiles.Spec(serve(cut = 90_000), sha(data), data.size.toLong(), 1_000_000), File(dir, "work"), File(dir, "gn"),
            unpack, { Long.MAX_VALUE }, { i.cancel() }, { states += it })
        assertEquals(Phase.IDLE, i.run().phase)
        assertEquals(90_000L, File(dir, "work/rootfs.part").length())
    }

    @Test fun packagedManifestIsValid() {
        val spec = GameFiles.parseSpec(File("src/main/assets/windows-games.json").readText())
        assertEquals(123L, spec.megabytes)
        assertTrue(runCatching { GameFiles.parseSpec("""{"url":"http://a/b","sha256":"${"0".repeat(64)}","size":1,"unpacked":1}""") }.isFailure)
    }
}
