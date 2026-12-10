#!/usr/bin/env bash
# Fetch Debian's arm64 glibc Box64 package and verify it against Debian metadata.
# Usage: scripts/fetch-box64-glibc.sh (no args; output under build/gamenative/box64-glibc)
# Needs: net
# SPDX-License-Identifier: GPL-3.0-or-later
# Fetch Debian's arm64 glibc Box64 package and verify it against Debian metadata.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
OUT="$ROOT/build/gamenative/box64-glibc"
DL="$ROOT/build/gamenative/downloads"
mkdir -p "$OUT" "$DL"

# Prefer trixie when it meets the minimum; otherwise use the newest suitable
# package in trixie-backports or sid. The index SHA256 authenticates the .deb.
META="$DL/box64-debian-arm64.env"
python3 - "$META" <<'PY'
import lzma, re, sys, urllib.request

minimum = (0, 3, 6)
def version_key(v):
    # Debian Box64 versions here have numeric upstream versions followed by
    # packaging revisions. The version floor is upstream-only.
    m = re.match(r"^(\d+)\.(\d+)\.(\d+)", v)
    return tuple(map(int, m.groups())) if m else (0, 0, 0)

choices = []
for suite in ("trixie", "trixie-backports", "sid"):
    url = f"https://deb.debian.org/debian/dists/{suite}/main/binary-arm64/Packages.xz"
    try:
        with urllib.request.urlopen(url, timeout=45) as response:
            data = lzma.decompress(response.read()).decode("utf-8", "replace")
    except Exception as exc:
        print(f"warning: cannot read {suite} Packages index: {exc}", file=sys.stderr)
        continue
    for stanza in data.split("\n\n"):
        fields = {}
        for line in stanza.splitlines():
            if line and not line[0].isspace() and ": " in line:
                key, value = line.split(": ", 1)
                fields[key] = value
        if fields.get("Package") != "box64" or fields.get("Architecture") != "arm64":
            continue
        if version_key(fields.get("Version", "")) < minimum:
            continue
        if not all(fields.get(k) for k in ("Version", "Filename", "SHA256")):
            continue
        choices.append((suite, fields["Version"], fields["Filename"], fields["SHA256"], url))
        break

if not choices:
    raise SystemExit("no Debian arm64 box64 package >= 0.3.6 found in trixie, trixie-backports, or sid")

# Prefer the newest suitable version; on ties use trixie, backports, then sid.
priority = {"trixie": 0, "trixie-backports": 1, "sid": 2}
suite, version, filename, sha, index_url = min(
    choices, key=lambda x: (-version_key(x[1])[0], -version_key(x[1])[1], -version_key(x[1])[2], priority[x[0]])
)
deb_url = "https://deb.debian.org/debian/" + filename
with open(sys.argv[1], "w", encoding="utf-8") as f:
    for key, value in (("SUITE", suite), ("VERSION", version), ("URL", deb_url),
                       ("SHA256", sha), ("INDEX_URL", index_url)):
        f.write(f"{key}={value}\n")
PY

# Restrict generated metadata to expected simple fields before sourcing it.
grep -Eq '^SUITE=(trixie|trixie-backports|sid)$' "$META"
grep -Eq '^VERSION=[0-9][A-Za-z0-9.+:~-]*$' "$META"
grep -Eq '^URL=https://deb\.debian\.org/debian/pool/main/.+\.deb$' "$META"
grep -Eq '^SHA256=[0-9a-f]{64}$' "$META"
# shellcheck source=/dev/null  # generated metadata, guarded by the greps above
source "$META"

DEB="$DL/box64_${VERSION}_arm64.deb"
actual="$(sha256sum "$DEB" 2>/dev/null | cut -d' ' -f1 || true)"
if [[ "$actual" != "$SHA256" ]]; then
  rm -f "$DEB" "$DEB.part"
  curl -fL --retry 3 --connect-timeout 20 -o "$DEB.part" "$URL"
  actual="$(sha256sum "$DEB.part" | cut -d' ' -f1)"
  [[ "$actual" == "$SHA256" ]] || { rm -f "$DEB.part"; echo "SHA256 mismatch: expected $SHA256 got $actual" >&2; exit 1; }
  mv "$DEB.part" "$DEB"
fi

STAGE="$(mktemp -d "$OUT/.extract.XXXXXX")"
trap 'rm -rf "$STAGE"' EXIT
dpkg-deb -x "$DEB" "$STAGE"
[[ -s "$STAGE/usr/bin/box64" ]] || { echo "Debian package has no usr/bin/box64" >&2; exit 1; }
rm -rf "${OUT:?}/usr" "${OUT:?}/etc" "${OUT:?}/box64"
mkdir -p "$OUT/usr/bin"
install -m 0755 "$STAGE/usr/bin/box64" "$OUT/box64"
if [[ -f "$STAGE/etc/box64.box64rc" ]]; then
  mkdir -p "$OUT/etc"
  cp -a "$STAGE/etc/box64.box64rc" "$OUT/etc/"
fi
if [[ -d "$STAGE/usr/lib/box64-x86_64-linux-gnu" ]]; then
  mkdir -p "$OUT/usr/lib"
  cp -a "$STAGE/usr/lib/box64-x86_64-linux-gnu" "$OUT/usr/lib/"
fi

cat > "$OUT/SOURCE.txt" <<SOURCE_END
URL=$URL
VERSION=$VERSION
SHA256=$SHA256
LICENSE=MIT
INDEX_URL=$INDEX_URL
SUITE=$SUITE
SOURCE_END
echo "Debian arm64 Box64 $VERSION staged at $OUT (suite: $SUITE)"
