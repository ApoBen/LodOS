#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Unit tests for tools/license-audit.py."""

import importlib.util
from pathlib import Path
import subprocess
import tempfile
import unittest

AUDIT_PATH = Path(__file__).resolve().parent / "license-audit.py"
SPEC = importlib.util.spec_from_file_location("license_audit", AUDIT_PATH)
assert SPEC and SPEC.loader
license_audit = importlib.util.module_from_spec(SPEC)
SPEC.loader.exec_module(license_audit)


class LicenseAuditTests(unittest.TestCase):
    def _init_git(self, root: Path) -> None:
        subprocess.run(["git", "-C", str(root), "init", "-q"], check=True)
        subprocess.run(["git", "-C", str(root), "add", "-A"], check=True)
        subprocess.run(
            ["git", "-C", str(root), "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "init"],
            check=True,
        )

    def test_gpl_lgpl_mit_apache_proot_vs_proprietary_eula(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / "main.c").write_text("int main(void) { return 0; }\n", encoding="utf-8")

            # 1) GPL-3.0 with the word "proprietary" in body
            gpl3 = root / "third_party" / "gpl3_proj"
            gpl3.mkdir(parents=True)
            (gpl3 / "COPYING").write_text(
                "                    GNU GENERAL PUBLIC LICENSE\n"
                "                       Version 3, 29 June 2007\n\n"
                "  The licenses for most software and other practical works are designed\n"
                "to take away your freedom to share and change the works. By contrast,\n"
                "some licenses are for proprietary programs.\n",
                encoding="utf-8",
            )

            # 2) LGPL-2.1 with "proprietary" in body
            lgpl21 = root / "third_party" / "lgpl21_proj"
            lgpl21.mkdir(parents=True)
            (lgpl21 / "LICENSE").write_text(
                "                  GNU LESSER GENERAL PUBLIC LICENSE\n"
                "                       Version 2.1, February 1999\n\n"
                "Most software is proprietary.\n",
                encoding="utf-8",
            )

            # 3) MIT
            mit = root / "third_party" / "mit_proj"
            mit.mkdir(parents=True)
            (mit / "LICENSE").write_text(
                "MIT License\n\nPermission is hereby granted, free of charge, to any person.\n",
                encoding="utf-8",
            )

            # 4) Apache-2.0
            apache = root / "third_party" / "apache_proj"
            apache.mkdir(parents=True)
            (apache / "LICENSE").write_text(
                "                                 Apache License\n"
                "                           Version 2.0, January 2004\n",
                encoding="utf-8",
            )

            # 5) PRoot-style notice + GPL-2.0-or-later
            proot = root / "third_party" / "proot_proj"
            proot.mkdir(parents=True)
            (proot / "COPYING").write_text(
                "Copyright (C) 2014 STMicroelectronics\n\n"
                "This program is free software; you can redistribute it and/or\n"
                "modify it under the terms of the GNU General Public License as\n"
                "published by the Free Software Foundation; either version 2 of\n"
                "the License, or (at your option) any later version.\n",
                encoding="utf-8",
            )

            # 6) GPL-2.0-only (separate process compatible)
            gpl2only = root / "third_party" / "gpl2only_proj"
            gpl2only.mkdir(parents=True)
            (gpl2only / "COPYING").write_text(
                "                    GNU GENERAL PUBLIC LICENSE\n"
                "                       Version 2, June 1991\n",
                encoding="utf-8",
            )

            self._init_git(root)
            md_ok = root / "audit-ok.md"
            rc_ok = license_audit.main([str(root), "--markdown", str(md_ok)])
            self.assertEqual(rc_ok, 0)

            # 7) Add a real proprietary EULA -> must return 2
            eula = root / "third_party" / "eula_proj"
            eula.mkdir(parents=True)
            (eula / "LICENSE").write_text(
                "ACME END USER LICENSE AGREEMENT\n"
                "All rights reserved. This proprietary software may not be redistributed.\n",
                encoding="utf-8",
            )
            subprocess.run(["git", "-C", str(root), "add", "-A"], check=True)
            subprocess.run(
                ["git", "-C", str(root), "-c", "user.name=t", "-c", "user.email=t@t", "commit", "-qm", "eula"],
                check=True,
            )
            rc_bad = license_audit.main([str(root)])
            self.assertEqual(rc_bad, 2)

    def test_gitignored_local_only_never_incompat(self) -> None:
        with tempfile.TemporaryDirectory() as tmp:
            root = Path(tmp)
            (root / ".gitignore").write_text("third_party/src/\n", encoding="utf-8")
            (root / "main.c").write_text("int main(void) { return 0; }\n", encoding="utf-8")
            (root / "patches" / "demo").mkdir(parents=True)
            (root / "patches" / "demo" / "README.md").write_text("License: MIT\n", encoding="utf-8")
            self._init_git(root)

            local_proj = root / "third_party" / "src" / "local_vendor"
            local_proj.mkdir(parents=True)
            (local_proj / "LICENSE").write_text("All rights reserved.\n", encoding="utf-8")

            md = root / "report.md"
            rc = license_audit.main([str(root), "--markdown", str(md)])
            self.assertEqual(rc, 0)
            text = md.read_text(encoding="utf-8")
            self.assertIn("Local-only (not shipped)", text)
            self.assertIn("third_party/src/local_vendor", text)


if __name__ == "__main__":
    unittest.main()
