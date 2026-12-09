#!/usr/bin/env python3
# test_check_arch_paths.py: tests for check-arch-paths.py

import sys
import os
import tempfile
import subprocess

ROOT = os.path.dirname(os.path.dirname(__file__))

def test_existing_path():
    """Test that an existing path passes"""
    with tempfile.TemporaryDirectory() as tmpdir:
        docs_dir = os.path.join(tmpdir, "docs")
        os.makedirs(docs_dir)
        doc_path = os.path.join(docs_dir, "ARCHITECTURE.md")
        with open(doc_path, "w", encoding="utf-8") as f:
            f.write("This is a test `android/app/build.gradle.kts` file.\n")
        # Add the path to git
        subprocess.run(["git", "-C", tmpdir, "init"], check=True, capture_output=True)
        subprocess.run(["git", "-C", tmpdir, "config", "user.email", "test@test.com"], check=True, capture_output=True)
        subprocess.run(["git", "-C", tmpdir, "config", "user.name", "Test"], check=True, capture_output=True)
        app_dir = os.path.join(tmpdir, "android/app")
        os.makedirs(app_dir)
        with open(os.path.join(app_dir, "build.gradle.kts"), "w") as f:
            f.write("test\n")
        subprocess.run(["git", "-C", tmpdir, "add", "."], check=True, capture_output=True)
        subprocess.run(["git", "-C", tmpdir, "commit", "-m", "test"], check=True, capture_output=True)

        result = subprocess.run(
            [sys.executable, os.path.join(ROOT, "tools", "check-arch-paths.py"), tmpdir],
            capture_output=True,
            text=True
        )
        assert result.returncode == 0, f"Expected success, got {result.returncode}: {result.stdout}{result.stderr}"
        assert "OK" in result.stdout, f"Expected OK in output, got {result.stdout}"

def test_missing_path():
    """Test that a missing path fails"""
    with tempfile.TemporaryDirectory() as tmpdir:
        docs_dir = os.path.join(tmpdir, "docs")
        os.makedirs(docs_dir)
        doc_path = os.path.join(docs_dir, "ARCHITECTURE.md")
        with open(doc_path, "w", encoding="utf-8") as f:
            f.write("This is a test `android/app/nonexistent.kts` file.\n")
        # Add a related but different path to git
        with open(os.path.join(tmpdir, "android/app/build.gradle.kts"), "w") as f:
            f.write("test\n")
        subprocess.run(["git", "-C", tmpdir, "init"], check=True, capture_output=True)
        subprocess.run(["git", "-C", tmpdir, "config", "user.email", "test@test.com"], check=True, capture_output=True)
        subprocess.run(["git", "-C", tmpdir, "config", "user.name", "Test"], check=True, capture_output=True)
        subprocess.run(["git", "-C", tmpdir, "add", "."], check=True, capture_output=True)
        subprocess.run(["git", "-C", tmpdir, "commit", "-m", "test"], check=True, capture_output=True)

        result = subprocess.run(
            [sys.executable, os.path.join(ROOT, "tools", "check-arch-paths.py"), tmpdir],
            capture_output=True,
            text=True
        )
        assert result.returncode == 1, f"Expected failure, got {result.returncode}: {result.stdout}{result.stderr}"
        assert "MISSING" in result.stdout, f"Expected MISSING in output, got {result.stdout}"
        assert "android/app/nonexistent.kts" in result.stdout, f"Expected path in output, got {result.stdout}"

def test_http_link_ignored():
    """Test that http links are ignored"""
    with tempfile.TemporaryDirectory() as tmpdir:
        docs_dir = os.path.join(tmpdir, "docs")
        os.makedirs(docs_dir)
        doc_path = os.path.join(docs_dir, "ARCHITECTURE.md")
        with open(doc_path, "w", encoding="utf-8") as f:
            f.write("This is a test `https://github.com/example/repo` link.\n")
        # Add a real path to git
        with open(os.path.join(tmpdir, "android/app/build.gradle.kts"), "w") as f:
            f.write("test\n")
        subprocess.run(["git", "-C", tmpdir, "init"], check=True, capture_output=True)
        subprocess.run(["git", "-C", tmpdir, "config", "user.email", "test@test.com"], check=True, capture_output=True)
        subprocess.run(["git", "-C", tmpdir, "config", "user.name", "Test"], check=True, capture_output=True)
        subprocess.run(["git", "-C", tmpdir, "add", "."], check=True, capture_output=True)
        subprocess.run(["git", "-C", tmpdir, "commit", "-m", "test"], check=True, capture_output=True)

        result = subprocess.run(
            [sys.executable, os.path.join(ROOT, "tools", "check-arch-paths.py"), tmpdir],
            capture_output=True,
            text=True
        )
        assert result.returncode == 0, f"Expected success, got {result.returncode}: {result.stdout}{result.stderr}"
        assert "OK" in result.stdout, f"Expected OK in output, got {result.stdout}"

if __name__ == "__main__":
    test_existing_path()
    test_missing_path()
    test_http_link_ignored()
    print("All tests passed!")
