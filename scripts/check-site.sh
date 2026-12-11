#!/bin/bash
# Guard: every <img> in docs/site/index.html has an existing src under docs/site/
# and a non-empty alt; README.md local image links exist. No network.
set -u; export LC_ALL=C
cd "$(git rev-parse --show-toplevel)" || exit 1
SITE_DIR="${SITE_DIR:-docs/site}"
offenders=$(
  grep -o '<img[^>]*>' "$SITE_DIR/index.html" 2>/dev/null | while IFS= read -r tag; do
    src=$(printf '%s' "$tag" | grep -o 'src="[^"]*"' | head -1 | sed 's/^src="//; s/"$//')
    alt=$(printf '%s' "$tag" | grep -o 'alt="[^"]*"' | head -1 | sed 's/^alt="//; s/"$//')
    msg=""
    if [ -z "$src" ]; then msg="no src"
    elif [ ! -f "$SITE_DIR/$src" ]; then msg="src missing: $src"
    fi
    if [ -z "$alt" ]; then msg="${msg:+$msg; }empty/missing alt"; fi
    [ -n "$msg" ] && echo "$SITE_DIR/index.html: $msg [$tag]"
  done
  if [ -f README.md ]; then
    grep -o '!\[[^]]*\]([^)]*)' README.md | grep -o '([^)]*)' | tr -d '()' |
      grep -v '^https\?://' | while IFS= read -r f; do
        [ -f "$f" ] || echo "README.md: image missing: $f"
      done
  fi
)
if [ -n "$offenders" ]; then
  echo "$offenders"
  exit 1
fi