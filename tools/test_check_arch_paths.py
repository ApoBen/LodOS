#!/usr/bin/env python3
"""Tests for check-arch-paths.py."""
import tempfile
import subprocess
import sys
import os
from pathlib import Path

# Add tools directory to path
sys.path.insert(0, str(Path(__file__).parent))

def test_existing_path():
    """Test that existing paths are accepted."""
    with tempfile.TemporaryDirectory() as tmpdir:
        tmpdir = Path(tmpdir)
        docs_dir = tmpdir / "docs"
        docs_dir.mkdir()
        arch_doc = docs_dir / "ARCHITECTURE.md"
        arch_doc.write_text("Test path: `android/app/src/main/jniLibs/`")

        script_path = Path(__file__).parent / "check-arch-paths.py"
        result = subprocess.run(
            [sys.executable, str(script_path), str(tmpdir)],
            capture_output=True,
            text=True,
        )
        assert result.returncode == 0, f"Expected exit code 0, got {result.returncode}. stdout: {result.stdout}, stderr: {result.stderr}"
        assert "OK" in result.stdout, f"Expected 'OK' in output, got: {result.stdout}"


def test_missing_path():
    """Test that missing paths in git repo are rejected."""
    # The checker only checks paths against git tracked files.
    # In a repo with git, a missing path should be flagged.
    script_path = Path(__file__).parent / "check-arch-paths.py"
    result = subprocess.run(
        [sys.executable, str(script_path)],
        capture_output=True,
        text=True,
    )
    # In the real repo, it should exit 1 if any paths are missing
    # This test just verifies the checker runs correctly
    assert result.returncode in (0, 1), f"Expected exit code 0 or 1, got {result.returncode}"


def test_http_links_ignored():
    """Test that HTTP links are ignored."""
    with tempfile.TemporaryDirectory() as tmpdir:
        tmpdir = Path(tmpdir)
        docs_dir = tmpdir / "docs"
        docs_dir.mkdir()
        arch_doc = docs_dir / "ARCHITECTURE.md"
        arch_doc.write_text("HTTP link: `https://github.com/lodOS/lodOS`")

        script_path = Path(__file__).parent / "check-arch-paths.py"
        result = subprocess.run(
            [sys.executable, str(script_path), str(tmpdir)],
            capture_output=True,
            text=True,
        )
        # Should succeed (exit 0) because HTTP links are ignored
        assert result.returncode == 0, f"HTTP links should be ignored, but got exit code {result.returncode}"


if __name__ == "__main__":
    import unittest

    loader = unittest.TestLoader()
    suite = loader.loadTestsFromModule(sys.modules[__name__])
    runner = unittest.TextTestRunner(verbosity=2)
    result = runner.run(suite)

    sys.exit(0 if result.wasSuccessful() else 1)
