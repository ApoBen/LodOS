#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Build the driver index JSON for the LodOS driver repo (T208).

Usage: scripts/make-driver-index.py [DIST_DIR] [--base-url URL]
  DIST_DIR   directory holding driver tarballs from scripts/package-gpu-driver.sh
             (default: build/dist under the repo root)
  --base-url URL under which the tarballs are published
             (default: https://github.com/ApoBen/LodOS/releases/download/drivers)
Output:      DIST_DIR/drivers-index.json

Each *.tar.gz is read in place (tarfile, no extraction). Its single top-level
directory must contain manifest.json; tarballs without one are skipped with a
warning on stderr. Output is deterministic (no timestamps, sorted keys).
Exit codes: 0 ok, 2 no valid tarball found, 1 other error.
"""
import argparse
import glob
import hashlib
import json
import os
import re
import sys
import tarfile

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
DEFAULT_DIST = os.path.join(ROOT, "build", "dist")
DEFAULT_BASE = "https://github.com/ApoBen/LodOS/releases/download/drivers"
INDEX_NAME = "drivers-index.json"
MANIFEST_RE = re.compile(r"^[^/]+/manifest\.json$")
MANIFEST_KEYS = ("name", "lib_sha256", "source_repo", "source_commit", "license", "arch")


def warn(msg):
    print("warning: " + msg, file=sys.stderr)


def read_manifest(path):
    """Return the parsed manifest.json of the tarball, or None (with warning)."""
    try:
        with tarfile.open(path, "r:gz") as tf:
            member = None
            for m in tf.getmembers():
                if m.isfile() and MANIFEST_RE.match(m.name):
                    member = m
                    break
            if member is None:
                warn("skipping %s: no <top>/manifest.json" % os.path.basename(path))
                return None
            fh = tf.extractfile(member)
            data = json.loads(fh.read().decode("utf-8"))
    except (tarfile.TarError, OSError, ValueError) as e:
        warn("skipping %s: unreadable (%s)" % (os.path.basename(path), e))
        return None
    if not isinstance(data, dict) or not data.get("name") or not data.get("lib_sha256"):
        warn("skipping %s: manifest lacks name/lib_sha256" % os.path.basename(path))
        return None
    return data


def sha256_file(path):
    h = hashlib.sha256()
    with open(path, "rb") as f:
        for chunk in iter(lambda: f.read(1 << 20), b""):
            h.update(chunk)
    return h.hexdigest()


def build_entry(path, base_url, manifest):
    fname = os.path.basename(path)
    entry = {
        "file": fname,
        "url": base_url.rstrip("/") + "/" + fname,
        "sha256": sha256_file(path),
        "size": os.path.getsize(path),
    }
    for k in MANIFEST_KEYS:
        entry[k] = manifest.get(k, "")
    return entry


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.split("\n")[0])
    ap.add_argument("dist_dir", nargs="?", default=DEFAULT_DIST)
    ap.add_argument("--base-url", default=DEFAULT_BASE)
    args = ap.parse_args(argv)

    dist = os.path.abspath(args.dist_dir)
    if not os.path.isdir(dist):
        warn("not a directory: %s" % dist)
        return 2

    drivers = []
    for path in sorted(glob.glob(os.path.join(dist, "*.tar.gz"))):
        if not os.path.isfile(path):
            continue
        manifest = read_manifest(path)
        if manifest is None:
            continue
        drivers.append(build_entry(path, args.base_url, manifest))

    if not drivers:
        warn("no valid driver tarball in %s" % dist)
        return 2

    index = {"schema": 1, "drivers": drivers}
    out = os.path.join(dist, INDEX_NAME)
    with open(out, "w", encoding="utf-8") as f:
        json.dump(index, f, sort_keys=True, indent=1)
        f.write("\n")
    print("wrote %s (%d driver(s))" % (out, len(drivers)))
    return 0


if __name__ == "__main__":
    sys.exit(main())
