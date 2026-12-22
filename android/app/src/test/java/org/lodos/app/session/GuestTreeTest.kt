// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.session

import java.io.File
import java.util.concurrent.TimeUnit
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Rule
import org.junit.Test
import org.junit.rules.TemporaryFolder

class GuestTreeTest {
    @get:Rule val tmp = TemporaryFolder()

    /**
     * Like proot: named proot, ignores SIGTERM, waits for its guest. (A caught signal is reset in children; an ignored
     * one would be inherited.) The guest stands for lodos-init and has a service below it.
     */
    private fun fakeProot(onTerm: String): Process {
        val dir = tmp.root.path
        File(dir, "guest").writeText("""
trap '$onTerm' TERM
bash -c 'trap "echo service-got-term >> $dir/order; exit 0" TERM; echo ready > $dir/service; while :; do sleep 0.1; done' &
service=$!
echo $$ > $dir/guest.pid
while :; do sleep 0.1; done
""")
        val proot = File(dir, "proot").apply {
            writeText("#!/bin/bash\ntrap ':' TERM\nbash $dir/guest &\nwhile kill -0 $! 2>/dev/null; do wait; done\n")
            setExecutable(true)
        }
        val p = ProcessBuilder(proot.path).start()
        val end = System.nanoTime() + 5_000_000_000
        while (!(File(dir, "service").isFile && File(dir, "guest.pid").isFile) && System.nanoTime() < end) Thread.sleep(20)
        return p
    }

    private fun alive(pid: String) = File("/proc/$pid/stat").let { it.isFile && !it.readText().contains(") Z ") }

    @Test fun onlyInitGetsSigtermAndItStopsItsServicesItself() {
        val order = File(tmp.root, "order")
        val p = fakeProot("echo init-got-term >> ${order.path}; sleep 0.5; echo init-stops-service >> ${order.path}; " +
            "kill \$service; wait \$service; echo init-done >> ${order.path}; exit 0")
        GuestTree(p).terminate()
        assertTrue(p.waitFor(5, TimeUnit.SECONDS))
        assertEquals(listOf("init-got-term", "init-stops-service", "service-got-term", "init-done"), order.readLines())
    }

    @Test fun killEndsOnlyWhatIgnoredTheRequest() {
        val p = fakeProot("")
        val guest = File(tmp.root, "guest.pid").readText().trim()
        val tree = GuestTree(p)
        tree.terminate()
        assertFalse(p.waitFor(500, TimeUnit.MILLISECONDS))
        assertTrue(alive(guest))
        tree.kill()
        assertTrue(p.waitFor(5, TimeUnit.SECONDS))
        Thread.sleep(200)
        assertFalse(alive(guest))
    }
}
