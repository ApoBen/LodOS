// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.guest

import java.io.File
import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Assert.fail
import org.junit.Before
import org.junit.Test

class BwrapSpawnerSocketServerTest {
    private lateinit var root: File
    private lateinit var paths: GuestPaths

    @Before fun setUp() {
        root = Files.createTempDirectory("bwrap-spawner-test").toFile()
        paths = GuestPaths(
            nativeLibDir = "/nlib",
            filesDir = File(root, "files").path,
            rootfsDir = File(root, "rootfs").apply { mkdirs() }.path,
            runDir = File(root, "files/run").apply { mkdirs() }.path,
            tmpDir = File(root, "cache").path,
        )
    }

    private fun req(vararg ops: String, argv: String = """["/usr/bin/true"]""", env: String = """{"TERM":"xterm"}""", cwd: String = "/app") =
        BwrapSpawnerSocketServer.buildBwrapSpec(
            paths,
            BwrapRequest.parse("""{"argv":$argv,"env":$env,"cwd":"$cwd","ops":[${ops.joinToString(",")}]}"""),
        )

    @Test fun bindFromRunDirMapsToHostRunDir() {
        val spec = req("""{"t":"bind","src":"/run/lodos/x","dest":"/app/x","try":false}""")
        assertTrue(spec.extraBinds.contains(File(paths.runDir, "x").path to "/app/x:ro"))
        assertEquals(GuestRunner.TAWCROOT, spec.runner)
    }

    @Test fun bindFromRootfsMapsToRootfsSource() {
        File(paths.rootfsDir, "usr/share/foo").mkdirs()
        val spec = req("""{"t":"bind","src":"/usr/share/foo","dest":"/app/foo","try":false}""")
        assertTrue(spec.extraBinds.contains(File(paths.rootfsDir, "usr/share/foo").path to "/app/foo:ro"))
        // proot mount point is created inside the rootfs, not under the host bind table
        assertTrue(File(paths.rootfsDir, "app/foo").isDirectory)
    }

    @Test fun rwBindOfRootfsDirBecomesSymlinkToGuestSource() {
        File(paths.rootfsDir, "home/lodos/.local/share/flatpak").mkdirs()
        val spec = req("""{"t":"bind","src":"/home/lodos/.local/share/flatpak","dest":"/home/lodos/.var/app/x/data/flatpak","try":false}""")
        val link = Files.readSymbolicLink(File(paths.rootfsDir, "home/lodos/.var/app/x/data/flatpak").toPath())
        assertEquals("/home/lodos/.local/share/flatpak", link.toString())
        assertFalse(spec.extraBinds.any { it.second.startsWith("/home/lodos/.var/app/x") })
    }

    @Test fun bindSourceThroughGuestSymlinkIsResolved() {
        File(paths.rootfsDir, "home/lodos/.local/share/flatpak/runtime/x/files").mkdirs()
        File(paths.rootfsDir, "home/lodos/.var/app/b/data").mkdirs()
        Files.createSymbolicLink(File(paths.rootfsDir, "home/lodos/.var/app/b/data/flatpak").toPath(),
            File("/home/lodos/.local/share/flatpak").toPath())
        val spec = req("""{"t":"bind","src":"/home/lodos/.var/app/b/data/flatpak/runtime/x/files","dest":"/usr","try":false}""")
        assertTrue(spec.extraBinds.contains(File(paths.rootfsDir, "home/lodos/.local/share/flatpak/runtime/x/files").path to "/usr:ro"))
    }

    @Test fun nestedFlatpakGetsSandboxVisibleBwrapShim() {
        val spec = req(env = """{"FLATPAK_BWRAP":"/usr/local/bin/lodos-bwrap"}""")
        assertEquals(BwrapSpawnerSocketServer.SANDBOX_SHIM, spec.extraEnv["FLATPAK_BWRAP"])
    }

    @Test fun explicitRwBindUnderAppStaysWritable() {
        File(paths.rootfsDir, "home/lodos/extra").mkdirs()
        val spec = req("""{"t":"bind","src":"/home/lodos/extra","dest":"/app/extra","try":false,"ro":false}""")
        assertTrue(spec.extraBinds.contains(File(paths.rootfsDir, "home/lodos/extra").path to "/app/extra"))
    }

    @Test fun runtimeEtcFontsBindReplacesGuestEtcFonts() {
        val rt = "/home/lodos/.local/share/flatpak/runtime/org.gnome.Platform/aarch64/51/files"
        File(paths.rootfsDir, "$rt/etc/fonts").mkdirs()
        val spec = req(
            """{"t":"bind","src":"$rt","dest":"/usr","try":false}""",
            """{"t":"bind","src":"$rt/etc/fonts","dest":"/etc/fonts","try":false}""",
        )
        assertTrue(spec.extraBinds.contains(File(paths.rootfsDir, "$rt/etc/fonts").path to "/etc/fonts:ro"))
        assertFalse(spec.extraBinds.any { it.second == "/etc/fonts" }) // the guest-side bind is not a plain /etc/fonts
    }

    @Test fun dotDotEscapeIsRejected() {
        for (bad in listOf("/../etc/passwd", "/app/../../etc")) {
            try {
                req("""{"t":"dir","dest":"$bad"}""")
                fail("expected rejection of $bad")
            } catch (_: IllegalArgumentException) {
            }
        }
        try {
            req("""{"t":"bind","src":"/../../x","dest":"/app/x","try":false}""")
            fail("expected rejection of src escape")
        } catch (_: IllegalArgumentException) {
        }
    }

    @Test fun tryBindWithMissingSourceIsSkipped() {
        val spec = req("""{"t":"bind","src":"/usr/nope","dest":"/app/nope","try":true}""")
        assertFalse(spec.extraBinds.any { it.second == "/app/nope" })
    }

    @Test fun rootAndSelfBindsAreSkipped() {
        val spec = req("""{"t":"bind","src":"/","dest":"/","try":false}""", """{"t":"dev","dest":"/dev"}""", """{"t":"proc","dest":"/proc"}""")
        assertTrue(spec.extraBinds.none { it.second == "/" })
    }

    @Test fun dirSymlinkFileAreMaterializedInRootfs() {
        req(
            """{"t":"dir","dest":"/app/d","perms":493}""",
            """{"t":"symlink","target":"/usr/bin/x","dest":"/usr/lnk"}""",
            """{"t":"file","dest":"/app/f","data":"aGk=","perms":384}""",
            """{"t":"file","dest":"/etc/skipped","data":"aGk=","perms":384}""",
        )
        assertTrue(File(paths.rootfsDir, "app/d").isDirectory)
        val lnk = File(paths.rootfsDir, "usr/lnk").toPath()
        assertTrue(Files.isSymbolicLink(lnk))
        assertEquals("/usr/bin/x", Files.readSymbolicLink(lnk).toString())
        assertEquals("hi", File(paths.rootfsDir, "app/f").readText())
        assertFalse(File(paths.rootfsDir, "etc/skipped").exists()) // guest /etc is never rewritten
    }

    @Test fun dirUnderRunLodosMaterializesInHostRunDir() {
        req("""{"t":"dir","dest":"/run/lodos/sub"}""")
        assertTrue(File(paths.runDir, "sub").isDirectory)
    }

    @Test fun argvEnvCwdPassThroughAsUserNotRoot() {
        val spec = req(argv = """["/bin/sh","-c","id"]""", env = """{"A":"1","B=x":"no"}""", cwd = "/work")
        assertEquals(listOf("/usr/bin/env", "-C", "/work", "/bin/sh", "-c", "id"), spec.cmd)
        assertEquals("/work", spec.workDir)
        assertEquals("1", spec.extraEnv["A"])
        assertFalse(spec.extraEnv.containsKey("B=x"))
        assertEquals(1000, spec.identity.uid)
        assertFalse(spec.identity.isRoot)
        assertEquals(GuestRunner.TAWCROOT, spec.runner)
        assertTrue(spec.prootFastFstat)
    }

    @Test fun invalidRequestsAreRejected() {
        for (bad in listOf(
            """{"argv":[],"cwd":"/"}""",
            """{"argv":["a",1],"cwd":"/"}""",
            """{"argv":["a"],"cwd":"rel"}""",
            """{"argv":["a"],"cwd":"/","env":[]}""",
            """{"argv":["a"],"cwd":"/","ops":["x"]}""",
        )) {
            try {
                BwrapRequest.parse(bad)
                fail("expected rejection of $bad")
            } catch (_: IllegalArgumentException) {
            }
        }
    }

    @Test fun unsupportedOpIsRejected() {
        try {
            req("""{"t":"tmpfs-magic","dest":"/x"}""")
            fail("expected unsupported op rejection")
        } catch (_: IllegalArgumentException) {
        }
    }

    @Test fun x11SocketStaysInPlaceInsteadOfBecomingASelfSymlink() {
        // T667: flatpak binds the X11 socket onto itself; linking it would break the socket
        val dir = File(paths.rootfsDir, "tmp/.X11-unix").apply { mkdirs() }
        val sock = File(dir, "X0").apply { createNewFile() }
        val spec = req("""{"t":"bind","src":"/tmp/.X11-unix/X0","dest":"/tmp/.X11-unix/X0","try":false}""")
        assertTrue(sock.isFile)
        assertFalse(Files.isSymbolicLink(sock.toPath()))
        assertFalse(spec.extraBinds.any { it.second.startsWith("/tmp/.X11-unix") })
    }

    @Test fun systemBusProxyNeverReplacesGuestSystemBusSocket() {
        // T678: the proxy symlink replaced the real guest system bus socket -> Bazaar crashed (malcontent)
        val sock = File(paths.rootfsDir, "run/dbus/system_bus_socket").apply { parentFile.mkdirs(); createNewFile() }
        File(paths.runDir, ".dbus-proxy").mkdirs()
        val spec = req("""{"t":"bind","src":"/run/lodos/.dbus-proxy/system-bus-proxy-X","dest":"/run/dbus/system_bus_socket","try":false}""")
        assertTrue(sock.isFile)
        assertFalse(Files.isSymbolicLink(sock.toPath()))
        assertFalse(spec.extraBinds.any { it.second.startsWith("/run/dbus") })
    }

    @Test fun flatpakWaylandSocketTargetsSessionSocket() {
        assertEquals("/run/lodos/wayland-0", BwrapSpawnerSocketServer.socketLinkTarget("/run/flatpak/wayland-0", "/run/lodos/.flatpak/wl/x"))
        assertEquals("/run/lodos/.dbus-proxy/p", BwrapSpawnerSocketServer.socketLinkTarget("/run/flatpak/bus", "/run/lodos/.dbus-proxy/p"))
    }
}
