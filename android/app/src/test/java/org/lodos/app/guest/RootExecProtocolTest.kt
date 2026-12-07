// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.guest

import java.nio.file.Files
import org.junit.Assert.assertEquals
import org.junit.Assert.assertFalse
import org.junit.Assert.assertTrue
import org.junit.Test

class RootExecProtocolTest {
    @Test fun acceptsValidRequestAndFormatsAuditLogWithoutEnvValues() {
        val json = """{"v":1,"argv":["apt-get","install","-y","cowsay"],"cwd":"/home/lodos","env":{"TERM":"xterm-256color","DEBIAN_FRONTEND":"noninteractive"}}"""
        val res = RootExecProtocol.parseRequest(json)
        assertTrue(res is RootExecProtocol.ParseResult.Ok)
        val req = (res as RootExecProtocol.ParseResult.Ok).request
        assertEquals(listOf("apt-get", "install", "-y", "cowsay"), req.argv)
        assertEquals("/home/lodos", req.cwd)
        assertEquals(mapOf("TERM" to "xterm-256color", "DEBIAN_FRONTEND" to "noninteractive"), req.env)

        val logLine = RootExecProtocol.formatAuditLog(req)
        assertTrue(logLine.contains("apt-get install -y cowsay"))
        assertTrue(logLine.contains("cwd=/home/lodos"))
        assertTrue(logLine.contains("TERM"))
        assertFalse(logLine.contains("xterm-256color"))
        assertFalse(logLine.contains("noninteractive"))
    }

    @Test fun rejectsUnknownFieldsOversizedPayloadAndNonWhitelistedEnv() {
        val unknownTop = """{"v":1,"argv":["id"],"cwd":"/","extra":"nope"}"""
        assertTrue(RootExecProtocol.parseRequest(unknownTop) is RootExecProtocol.ParseResult.Error)

        val badEnv = """{"v":1,"argv":["id"],"cwd":"/","env":{"LD_PRELOAD":"/tmp/evil.so"}}"""
        assertTrue(RootExecProtocol.parseRequest(badEnv) is RootExecProtocol.ParseResult.Error)

        val badCwd = """{"v":1,"argv":["id"],"cwd":"/home/lodos/../root"}"""
        assertTrue(RootExecProtocol.parseRequest(badCwd) is RootExecProtocol.ParseResult.Error)

        val emptyArgv = """{"v":1,"argv":[],"cwd":"/"}"""
        assertTrue(RootExecProtocol.parseRequest(emptyArgv) is RootExecProtocol.ParseResult.Error)

        val badVersion = """{"v":2,"argv":["id"],"cwd":"/"}"""
        assertTrue(RootExecProtocol.parseRequest(badVersion) is RootExecProtocol.ParseResult.Error)

        val huge = "{" + "\"v\":1,\"argv\":[\"id\"],\"cwd\":\"/\",\"env\":{\"TERM\":\"" + "a".repeat(RootExecProtocol.MAX_REQUEST_BYTES) + "\"}}"
        assertTrue(RootExecProtocol.parseRequest(huge) is RootExecProtocol.ParseResult.Error)
    }

    @Test fun parsesAllowedSignalsAndRejectsUnknownOrDisallowedSignals() {
        assertEquals(RootExecProtocol.SignalResult.Ok(2), RootExecProtocol.parseSignal("""{"v":1,"sig":2}"""))
        assertEquals(RootExecProtocol.SignalResult.Ok(15), RootExecProtocol.parseSignal("""{"v":1,"sig":15}"""))
        assertTrue(RootExecProtocol.parseSignal("""{"v":1,"sig":9}""") is RootExecProtocol.SignalResult.Error)
        assertTrue(RootExecProtocol.parseSignal("""{"v":1,"sig":2,"extra":1}""") is RootExecProtocol.SignalResult.Error)
        assertTrue(RootExecProtocol.parseSignal("""{"v":2,"sig":2}""") is RootExecProtocol.SignalResult.Error)
    }

    @Test fun rootExecSpecUsesProotRootAndDisablesFastFstat() {
        val rootfs = Files.createTempDirectory("root-exec-spec").toFile().absolutePath
        val paths = GuestPaths("/nlib", "/files", rootfs, "/files/run", "/cache/tmp")
        val req = RootExecProtocol.ExecRequest(
            argv = listOf("apt-get", "install", "-y", "cowsay"),
            cwd = "/home/lodos",
            env = mapOf("TERM" to "xterm-256color"),
        )
        val spec = RootExecSocketServer.buildRootSpec(paths, req)
        assertEquals(GuestIdentity.ROOT, spec.identity)
        assertEquals(GuestRunner.PROOT, spec.runner)
        assertFalse(spec.prootFastFstat)
        assertEquals("/home/lodos", spec.workDir)

        val argv = GuestLaunch.buildArgv(spec)
        val env = GuestLaunch.buildEnv(spec)
        assertEquals("/nlib/libproot.so", argv[0])
        assertTrue("-0" in argv)
        assertFalse(GuestLaunch.PROOT_FAST_FSTAT_ENV in env)
        assertEquals("lodos", env["HOSTNAME"])
        assertEquals("xterm-256color", env["TERM"])
    }
}
