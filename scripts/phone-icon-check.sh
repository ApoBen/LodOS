#!/usr/bin/env bash
# T659: Phosh'ta uygulama ikonları kayıp/gri sorunu kontrolü. Her .desktop
# Icon= değerini tema zincirinde çözer, gdk-pixbuf SVG yükleyicisini ve tema
# önbelleklerini doğrular; eksik olanları listeler ve sonda ICONS_MISSING=n
# yazdırır (0 = hepsi yerinde). Hedef: emülatör-5554'teki guest rootfs'i
# (yoksa host build/pc-rootfs); ikisi de yoksa açıkça başarısız olur.
set -euo pipefail
SER="${ANDROID_SERIAL:-emulator-5554}"
GUEST="${GUEST:-/data/data/org.lodos.app/files/rootfs}"

say() { echo "[icon-check] $*"; }
die() { echo "[icon-check] $*" >&2; echo "ICONS_MISSING=999"; exit 2; }

command -v adb >/dev/null || die "adb yok"
adb wait-for-device
adb -s "$SER" shell true 2>/dev/null || die "$SER erişilemiyor"

# ---- hedef ağaç: guest (emülatör) yoksa host pc-rootfs ----
ROOT=""
if adb -s "$SER" shell "test -e $GUEST/usr/share/applications" 2>/dev/null; then
  ROOT="$GUEST"
  say "hedef: emülatör guest $GUEST"
elif [ -d build/pc-rootfs ]; then
  ROOT="$PWD/build/pc-rootfs"
  say "hedef: host $ROOT (guest rootfs'i kapalı)"
else
  die "ne guest rootfs ne build/pc-rootfs var; ikon denetlenecek ağaç yok"
fi

# rootfs içinde bir yolu kontrol et
have() {
  if [ -n "$GUEST" ] && [ "$ROOT" = "$GUEST" ]; then
    adb -s "$SER" shell "test -e $GUEST/$1" 2>/dev/null
  else
    test -e "$ROOT/$1"
  fi
}
# guest rootfs'i geçici dizine kopyala (statik analiz için); host ise kopyalama
WORK=$(mktemp -d /tmp/icon-check.XXXXXX); trap 'rm -rf "$WORK"' EXIT
if [ "$ROOT" = "$GUEST" ]; then
  say "guest ağacı $WORK'e çekiliyor..."
  adb -s "$SER" exec-out "tar -C $GUEST -cf - usr share etc" 2>/dev/null | tar -xf - -C "$WORK" || true
  DESKS="$WORK/usr/share/applications"
else
  DESKS="$ROOT/usr/share/applications"
fi

# ---- 1) temel ikon altyapısı ----
MISS=0
for f in usr/share/icons/hicolor/index.theme \
         usr/share/icons/Adwaita/index.theme; do
  have "$f" || { say "eksik: $f"; MISS=$((MISS+1)); }
done
# ---- 2) gdk-pixbuf SVG yükleyici (ikonların SVG render'ı için şart) ----
SVG_OK=0
if have usr/lib/x86_64-linux-gnu/gdk-pixbuf-2.0/2.10.0/loaders.cache; then
  # loaders.cache içinde svg satırı var mı
  if [ "$ROOT" = "$GUEST" ]; then
    adb -s "$SER" exec-out "cat $GUEST/usr/lib/x86_64-linux-gnu/gdk-pixbuf-2.0/2.10.0/loaders.cache" 2>/dev/null | grep -q svg && SVG_OK=1
  else
    grep -q svg "$ROOT/usr/lib/x86_64-linux-gnu/gdk-pixbuf-2.0/2.10.0/loaders.cache" && SVG_OK=1
  fi
fi
[ "$SVG_OK" = 1 ] || { say "eksik: gdk-pixbuf SVG yükleyici/loaders.cache"; MISS=$((MISS+1)); }
# ---- 3) tema zincirinde ikon çözümü ----
# .desktop Icon= -> hicolor/Adwaita/scalable+32x32/... zinciri; dosya adı
# genişletmesi PNG/SVG symbolic olabilir.
ICON_DIRS="usr/share/icons/hicolor/scalable/apps usr/share/icons/hicolor/48x48/apps \
usr/share/icons/hicolor/32x32/apps usr/share/icons/Adwaita/scalable/apps \
usr/share/icons/Adwaita/48x48/apps usr/share/pixmaps"
list_dirs() {
  if [ "$ROOT" = "$GUEST" ]; then
    for d in $ICON_DIRS; do adb -s "$SER" exec-out "ls $GUEST/$d 2>/dev/null" | tr -d '\r'; done
  else
    for d in $ICON_DIRS; do ls "$ROOT/$d" 2>/dev/null; done
  fi
}
AVAIL=$(list_dirs | sort -u)
DESKTOPS=$(find "$DESKS" -maxdepth 1 -name '*.desktop' ! -type l 2>/dev/null || true)
TOTAL=0
for d in $DESKTOPS; do
  # Phosh grid'inde görünmeyen .desktop'ları atla (NoDisplay / OnlyShowIn=GNOME)
  grep -q '^NoDisplay=true' "$d" && continue
  if grep -q '^OnlyShowIn=' "$d" && ! grep '^OnlyShowIn=' "$d" | grep -qE 'Phosh|GNOME-Flashback|'; then
    # OnlyShowIn listesinde Phosh yoksa atla; boş liste (=) her yerde gösterir
    osi=$(grep '^OnlyShowIn=' "$d" | cut -d= -f2)
    [ "$osi" = "" ] || echo "$osi" | grep -q 'Phosh' || continue
  fi
  name=$(grep -m1 '^Icon=' "$d" 2>/dev/null | cut -d= -f2-)
  [ -n "$name" ] || continue
  TOTAL=$((TOTAL+1))
  # tam ad veya kısa ad; .png/.svg/.xpm sonekleri denenir
  found=0
  for cand in "$name" "$name.png" "$name.svg" "$name.svgz" "$name.xpm"; do
    if echo "$AVAIL" | grep -qxF "$cand"; then found=1; break; fi
  done
  if [ "$found" != 1 ]; then
    say "eksik ikon: $name ($(basename "$d"))"
    MISS=$((MISS+1))
  fi
done
say "denetlenen .desktop: $TOTAL, eksik: $MISS"

# ---- 4) tema önbellekleri güncel mi (bayat cache gri ikon yapar) ----
if [ "$ROOT" = "$GUEST" ]; then
  for th in usr/share/icons/hicolor usr/share/icons/Adwaita; do
    adb -s "$SER" shell "test -e $GUEST/$th/icon-theme.cache" 2>/dev/null || \
      say "uyarı: $th/icon-theme.cache yok (ilk açılışta oluşur)"
  done
else
  for th in usr/share/icons/hicolor usr/share/icons/Adwaita; do
    [ -e "$ROOT/$th/icon-theme.cache" ] || say "uyarı: $th/icon-theme.cache yok"
  done
fi

echo "ICONS_MISSING=$MISS"
[ "$MISS" = 0 ]