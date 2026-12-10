#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for the guest/sudo/sudo shim (pure logic only).

The script has no .py extension, so it is loaded by path with
importlib.machinery.SourceFileLoader. No real setuid, /etc or system
state is touched.
"""

import json
import os
import sys
import unittest
from importlib.machinery import SourceFileLoader

_HERE = os.path.dirname(os.path.abspath(__file__))
sudo = SourceFileLoader("sudo_shim", os.path.join(_HERE, "sudo")).load_module()


class ParseArgsTests(unittest.TestCase):
    def test_plain_command(self):
        self.assertEqual(sudo.parse_args("sudo", ["ls", "-l"]), ["ls", "-l"])
        # argv0 basename decides the parser mode
        self.assertEqual(sudo.parse_args("/usr/local/bin/sudo", ["id"]), ["id"])

    def test_help_and_version_exit_zero(self):
        with self.assertRaises(sudo.ShimUsageError) as ctx:
            sudo.parse_args("sudo", ["-h"])
        self.assertEqual(ctx.exception.code, 0)
        with self.assertRaises(sudo.ShimUsageError) as ctx:
            sudo.parse_args("pkexec", ["--version"])
        self.assertEqual(ctx.exception.code, 0)

    def test_root_user_targets_ok(self):
        self.assertEqual(sudo.parse_args("sudo", ["-u", "root", "id"]), ["id"])
        self.assertEqual(sudo.parse_args("sudo", ["-uroot", "id"]), ["id"])
        self.assertEqual(sudo.parse_args("sudo", ["--user=0", "id"]), ["id"])
        self.assertEqual(
            sudo.parse_args("pkexec", ["--user", "root", "id"]), ["id"]
        )

    def test_non_root_target_rejected(self):
        with self.assertRaises(sudo.ShimUsageError):
            sudo.parse_args("sudo", ["-u", "bob", "id"])
        with self.assertRaises(sudo.ShimUsageError):
            sudo.parse_args("pkexec", ["--user=bob", "id"])

    def test_login_and_shell_modes(self):
        self.assertEqual(
            sudo.parse_args("sudo", ["-i", "ls"]),
            ["/bin/bash", "-l", "-c", "ls"],
        )
        self.assertEqual(
            sudo.parse_args("sudo", ["-i", "ls", "-l"]),
            ["/bin/bash", "-l", "-c", "ls -l"],
        )
        self.assertEqual(sudo.parse_args("sudo", ["-s"]), ["/bin/bash"])

    def test_no_command_is_usage_error(self):
        with self.assertRaises(sudo.ShimUsageError) as ctx:
            sudo.parse_args("sudo", ["-n"])
        self.assertNotEqual(ctx.exception.code, 0)


class FilterEnvTests(unittest.TestCase):
    def test_whitelist_only(self):
        env = {
            "PATH": "/usr/bin",  # not whitelisted
            "TERM": "xterm",
            "HOME": "/root",  # not whitelisted
            "LC_ALL": "C",
        }
        self.assertEqual(sudo.filter_env(env), {"LC_ALL": "C", "TERM": "xterm"})

    def test_nul_bytes_dropped(self):
        env = {"TERM": "xterm\x00evil", "LANG": "en_US.UTF-8", "TZ": "UTC"}
        out = sudo.filter_env(env)
        self.assertNotIn("TERM", out)
        self.assertEqual(out, {"LANG": "en_US.UTF-8", "TZ": "UTC"})


class BuildPayloadTests(unittest.TestCase):
    def test_payload_json_line(self):
        payload = sudo.build_request_payload(
            ["id", "-u"], "/tmp", {"TERM": "xterm"}
        )
        self.assertTrue(payload.endswith(b"\n"))
        obj = json.loads(payload.decode("utf-8"))
        self.assertEqual(obj["v"], sudo.PROTOCOL_VERSION)
        self.assertEqual(obj["argv"], ["id", "-u"])
        self.assertEqual(obj["cwd"], "/tmp")
        self.assertEqual(obj["env"], {"TERM": "xterm"})


if __name__ == "__main__":
    unittest.main()