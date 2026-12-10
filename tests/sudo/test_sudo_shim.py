#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for the guest sudo/pkexec shim protocol and CLI."""

from __future__ import annotations

import array
import importlib.machinery
import importlib.util
import json
import os
from pathlib import Path
import signal
import socket
import tempfile
import threading
import time
import unittest

SUDO_PATH = Path(__file__).resolve().parents[2] / "guest" / "sudo" / "sudo"
loader = importlib.machinery.SourceFileLoader("lodos_sudo_shim", str(SUDO_PATH))
spec = importlib.util.spec_from_loader("lodos_sudo_shim", loader)
assert spec is not None
sudo_shim = importlib.util.module_from_spec(spec)
loader.exec_module(sudo_shim)


class SudoShimTests(unittest.TestCase):
    def test_parse_sudo_preserves_command_flags(self) -> None:
        cmd = sudo_shim.parse_args("/usr/local/bin/sudo", ["apt-get", "install", "-y", "cowsay"])
        self.assertEqual(cmd, ["apt-get", "install", "-y", "cowsay"])

    def test_parse_sudo_accepts_root_and_flags_rejects_non_root(self) -> None:
        self.assertEqual(
            sudo_shim.parse_args("sudo", ["-E", "-n", "-u", "root", "--", "id", "-u"]),
            ["id", "-u"],
        )
        self.assertEqual(
            sudo_shim.parse_args("sudo", ["-i"]),
            ["/bin/bash", "-l"],
        )
        with self.assertRaises(sudo_shim.ShimUsageError):
            sudo_shim.parse_args("sudo", ["-u", "nobody", "id"])

    def test_parse_pkexec_alias(self) -> None:
        self.assertEqual(
            sudo_shim.parse_args("/usr/local/bin/pkexec", ["--disable-internal-agent", "--user", "root", "id", "-u"]),
            ["id", "-u"],
        )
        with self.assertRaises(sudo_shim.ShimUsageError):
            sudo_shim.parse_args("pkexec", ["--user", "lodos", "id"])

    def test_filter_env_drops_unwhitelisted_and_nul(self) -> None:
        filtered = sudo_shim.filter_env({
            "TERM": "xterm-256color",
            "DEBIAN_FRONTEND": "noninteractive",
            "LD_PRELOAD": "/tmp/evil.so",
            "PATH": "/tmp/evil",
            "SECRET_TOKEN": "hunter2",
            "LANG": "bad\x00value",
        })
        self.assertEqual(filtered, {
            "DEBIAN_FRONTEND": "noninteractive",
            "TERM": "xterm-256color",
        })

    def test_send_request_passes_scm_rights_and_forwards_sigint(self) -> None:
        with tempfile.TemporaryDirectory() as td:
            sock_path = os.path.join(td, "root-exec.sock")
            srv = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
            srv.bind(sock_path)
            srv.listen(1)
            received: dict = {}

            def server_thread() -> None:
                conn, _ = srv.accept()
                with conn:
                    data, ancdata, _flags, _addr = conn.recvmsg(65536, socket.CMSG_SPACE(3 * 4))
                    fds: list[int] = []
                    for cmsg_level, cmsg_type, cmsg_data in ancdata:
                        if cmsg_level == socket.SOL_SOCKET and cmsg_type == socket.SCM_RIGHTS:
                            arr = array.array("i")
                            arr.frombytes(cmsg_data[: len(cmsg_data) - (len(cmsg_data) % arr.itemsize)])
                            fds.extend(arr)
                    received["request"] = json.loads(data.decode("utf-8").strip())
                    received["fds_count"] = len(fds)
                    for fd in fds:
                        os.close(fd)
                    # Wait until run_remote installed its forwarding handler; otherwise
                    # the default handler raises KeyboardInterrupt in the main thread (CI race).
                    deadline = time.monotonic() + 5
                    while signal.getsignal(signal.SIGINT) is signal.default_int_handler and time.monotonic() < deadline:
                        time.sleep(0.01)
                    # Trigger SIGINT to our own process while sudo waits for exit.
                    os.kill(os.getpid(), signal.SIGINT)
                    sig_line = conn.recv(4096).decode("utf-8").strip()
                    received["signal"] = json.loads(sig_line)
                    conn.sendall(b'{"type":"exit","code":130}\n')

            t = threading.Thread(target=server_thread, daemon=True)
            t.start()
            code = sudo_shim.run_remote(
                ["apt-get", "install", "-y", "cowsay"],
                "/home/lodos",
                {"TERM": "xterm-256color"},
                socket_path=sock_path,
            )
            t.join(timeout=5)
            srv.close()

            self.assertEqual(code, 130)
            self.assertEqual(received["fds_count"], 3)
            self.assertEqual(received["request"], {
                "v": 1,
                "argv": ["apt-get", "install", "-y", "cowsay"],
                "cwd": "/home/lodos",
                "env": {"TERM": "xterm-256color"},
            })
            self.assertEqual(received["signal"], {"v": 1, "sig": int(signal.SIGINT)})


if __name__ == "__main__":
    unittest.main()
