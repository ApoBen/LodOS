// SPDX-License-Identifier: GPL-3.0-or-later
// Copyright (C) 2026 LodOS contributors
package org.lodos.app.guest

/** Native fork+dup2+execve helper in liblodos_native.so for stdio fd-passing. */
internal object RootExecNative {
    init {
        System.loadLibrary("lodos_native")
    }

    external fun spawnWithStdio(
        argv: Array<String>,
        envp: Array<String>,
        stdinFd: Int,
        stdoutFd: Int,
        stderrFd: Int,
    ): Int

    external fun waitPid(pid: Int): Int

    external fun killProcessGroup(pid: Int, sig: Int): Int
}
