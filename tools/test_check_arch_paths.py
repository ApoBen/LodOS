#!/usr/bin/env python3 -I
"""Tests for check-arch-paths.py"""
import tempfile
import subprocess
import sys
import os
from pathlib import Path

def run_checker(root, content):
    """Run checker on temp ARCHITECTURE.md with given content."""
    arch_file = root / "docs" / "ARCHITECTURE.md"
    arch_file.parent.mkdir(parents=True, exist_ok=True)
    arch_file.write_text(content, encoding="utf-8")

    result = subprocess.run(
        [sys.executable, "-I", "tools/check-arch-paths.py", str(root)],
        capture_output=True,
        text=True,
    )
    return result.returncode, result.stdout.strip(), result.stderr.strip()

def test_existing_path():
    """Test that an existing path is not reported as missing."""
    with tempfile.TemporaryDirectory() as tmpdir:
        root = Path(tmpdir)
        tools_dir = root / "tools"
        tools_dir.mkdir()
        (tools_dir / "vkprobe").mkdir()

        arch_content = "# Architecture\ntest `tools/vkprobe/`"

        returncode, stdout, stderr = run_checker(root, arch_content)
        assert returncode == 0, f"Expected 0, got {returncode}: {stdout} {stderr}"
        assert "OK" in stdout, f"Expected 'OK' in output, got: {stdout}"
        print("✓ test_existing_path passed")

def test_missing_path():
    """Test that a missing path is reported as MISSING."""
    with tempfile.TemporaryDirectory() as tmpdir:
        root = Path(tmpdir)
        tools_dir = root / "tools"
        tools_dir.mkdir()

        arch_content = "# Architecture\ntest `tools/missing/path`"

        returncode, stdout, stderr = run_checker(root, arch_content)
        assert returncode != 0, f"Expected non-zero exit, got {returncode}"
        assert "MISSING" in stdout, f"Expected 'MISSING' in output, got: {stdout}"
        assert "tools/missing/path" in stdout, f"Expected path in output, got: {stdout}"
        print("✓ test_missing_path passed")

def test_http_link_ignored():
    """Test that http links are ignored (not reported as missing)."""
    with tempfile.TemporaryDirectory() as tmpdir:
        root = Path(tmpdir)
        tools_dir = root / "tools"
        tools_dir.mkdir()

        arch_content = "# Architecture\ntest `http://example.com`"

        returncode, stdout, stderr = run_checker(root, arch_content)
        assert returncode == 0, f"Expected 0, got {returncode}: {stdout} {stderr}"
        assert "OK" in stdout, f"Expected 'OK' in output, got: {stdout}"
        print("✓ test_http_link_ignored passed")

def test_multiple_paths():
    """Test that multiple paths are checked together."""
    with tempfile.TemporaryDirectory() as tmpdir:
        root = Path(tmpdir)
        tools_dir = root / "tools"
        tools_dir.mkdir()
        (tools_dir / "vkprobe").mkdir()

        arch_content = """
# Architecture

test `tools/vkprobe/path1`
test `tools/missing/path2`
test `tools/vkprobe/path3`
"""

        returncode, stdout, stderr = run_checker(root, arch_content)
        assert returncode != 0, f"Expected non-zero exit, got {returncode}"
        assert "MISSING" in stdout, f"Expected 'MISSING' in output, got: {stdout}"
        assert "tools/missing/path2" in stdout
        # Should not see the existing paths in MISSING section
        lines = stdout.split('\n')
        in_missing = False
        for line in lines:
            if 'MISSING paths:' in line:
                in_missing = True
            elif in_missing and line.strip():
                assert not line.startswith('tools/'), f"Found existing path in MISSING: {line}"
        print("✓ test_multiple_paths passed")

def test_path_count():
    """Test that correct number of paths is reported."""
    with tempfile.TemporaryDirectory() as tmpdir:
        root = Path(tmpdir)
        tools_dir = root / "tools"
        tools_dir.mkdir()
        (tools_dir / "vkprobe").mkdir()
        (tools_dir / "ahbprobe").mkdir()
        (tools_dir / "vk-gap.py").write_text("# test")

        arch_content = """
# Architecture
test `tools/vkprobe/`
test `tools/ahbprobe/`
test `tools/vk-gap.py`
"""

        returncode, stdout, stderr = run_checker(root, arch_content)
        assert returncode == 0, f"Expected 0, got {returncode}: {stdout} {stderr}"
        assert "OK 3 paths" in stdout, f"Expected 'OK 3 paths' in output, got: {stdout}"
        print("✓ test_path_count passed")

if __name__ == "__main__":
    test_existing_path()
    test_missing_path()
    test_http_link_ignored()
    test_multiple_paths()
    test_path_count()
    print("\n✓ All tests passed!")
