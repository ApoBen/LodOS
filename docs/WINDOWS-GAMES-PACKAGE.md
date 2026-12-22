# Windows games package

`lodos-windows-games-arm64.tar.zst` (123 MB, 1.07 GB unpacked) holds the extra files Windows games need. The app does not
contain it: it offers the download when a Windows game is started without them (`setup/GameFiles.kt`). **Not published yet.**

- Built by `scripts/make-wine-runtime.py` from the inputs pinned there by SHA-256. Every file must match a row of
  `scripts/wine-runtime/components.tsv`; the build stops on a file without a row.
- The app accepts only the size and SHA-256 in `assets/windows-games.json` (written by the same script) and resumes a cut download.

## What has to be published together

| File | Why |
|---|---|
| `lodos-windows-games-arm64.tar.zst` | the package; licence texts and the component list are in its `LICENSES/` |
| `lodos-windows-games-sources.tar` (231 MB) | sources of the components, at the same place as the package (LGPL-2.1 section 6, LGPL-3.0 section 4) |

The libraries stay separate `.so`/`.dll` files, so a user can replace them; keep it that way. The binaries are the builds
of GameNative, Winlator and Termux. The upstream version of each library is known; the exact patches of those library
builds are not proven. Wine is identical to GameNative's official release and its source is that exact commit.

## Copyleft parts (source is offered)

| Component | Version | Licence | Source |
|---|---|---|---|
| Wine (GameNative Proton 11 build) | proton-11.0-2-20261120 (a23e5548d1e4d8073f2a5a7ce5722cce05c4fda2) | LGPL-2.1-or-later | https://github.com/GameNative/proton-wine/archive/a23e5548d1e4d8073f2a5a7ce5722cce05c4fda2.tar.gz |
| android_sysvshm, in the Wine tree | a23e5548 | LGPL-2.1-or-later | https://github.com/GameNative/proton-wine/archive/a23e5548d1e4d8073f2a5a7ce5722cce05c4fda2.tar.gz |
| alsa-lib | 1.2.14 | LGPL-2.1-or-later | https://www.alsa-project.org/files/pub/lib/alsa-lib-1.2.14.tar.bz2 |
| android_alsa (Winlator) | Winlator | LGPL-2.1 | https://github.com/brunodev85/winlator/tree/e3b22cf07b8742c9d239ecd760ae5aa056b55bc6/android_alsa |
| PulseAudio client | 13.0 | LGPL-2.1-or-later | https://www.freedesktop.org/software/pulseaudio/releases/pulseaudio-13.0.tar.xz |
| libsndfile | 1.0.28 | LGPL-2.1-or-later | http://www.mega-nerd.com/libsndfile/files/libsndfile-1.0.28.tar.gz |
| GLib | 2.84.1 | LGPL-2.1-or-later | https://download.gnome.org/sources/glib/2.84/glib-2.84.1.tar.xz |
| GStreamer | 1.26.1 | LGPL-2.1-or-later | https://gstreamer.freedesktop.org/src/gstreamer/gstreamer-1.26.1.tar.xz |
| GStreamer bad plugins | 1.26.1 | LGPL-2.1-or-later | https://gstreamer.freedesktop.org/src/gst-plugins-bad/gst-plugins-bad-1.26.1.tar.xz |
| GStreamer good plugins | 1.26.1 | LGPL-2.1-or-later | https://gstreamer.freedesktop.org/src/gst-plugins-good/gst-plugins-good-1.26.1.tar.xz |
| GStreamer ugly plugins | 1.26.1 | LGPL-2.1-or-later | https://gstreamer.freedesktop.org/src/gst-plugins-ugly/gst-plugins-ugly-1.26.1.tar.xz |
| GStreamer base plugins | 1.26.1 | LGPL-2.1-or-later | https://gstreamer.freedesktop.org/src/gst-plugins-base/gst-plugins-base-1.26.1.tar.xz |
| mpg123 | 1.32.10 | LGPL-2.1 | https://www.mpg123.de/download/mpg123-1.32.10.tar.bz2 |
| GnuTLS | 3.8.9 | LGPL-2.1-or-later | https://www.gnupg.org/ftp/gcrypt/gnutls/v3.8/gnutls-3.8.9.tar.xz |
| Nettle | 3.10.1 | LGPL-3.0-or-later OR GPL-2.0-or-later | https://ftp.gnu.org/gnu/nettle/nettle-3.10.1.tar.gz |
| GMP | 6.3.0 | LGPL-3.0-or-later OR GPL-2.0-or-later | https://ftp.gnu.org/gnu/gmp/gmp-6.3.0.tar.xz |
| libidn2 | 2.3.1 | LGPL-3.0-or-later OR GPL-2.0-or-later | https://ftp.gnu.org/gnu/libidn/libidn2-2.3.1.tar.gz |
| libunistring | 1.3 | LGPL-3.0-or-later OR GPL-2.0-or-later | https://ftp.gnu.org/gnu/libunistring/libunistring-1.3.tar.xz |
| GNU libiconv | 1.18 | LGPL-2.1-or-later | https://ftp.gnu.org/gnu/libiconv/libiconv-1.18.tar.gz |

## Other parts (redistribution allowed with the licence text)

| Component | Version | Licence | Source |
|---|---|---|---|
| FEX-Emu | gn-13 | MIT | https://github.com/GameNative/FEX/archive/refs/tags/gn-13.tar.gz |
| bionic-vulkan-wrapper (Mesa fork) | GameNative build | MIT | https://github.com/leegao/bionic-vulkan-wrapper |
| libadrenotools | GameNative build | BSD-2-Clause | https://github.com/bylaws/libadrenotools |
| bcn_layer | GameNative build | MIT | https://github.com/Pipetto-crypto/bcn_layer |
| Mesa | 24.3.0-devel (9b8c6bf6f8) | MIT | https://gitlab.freedesktop.org/mesa/mesa |
| SDL2 | 2.32.6 | Zlib | https://github.com/libsdl-org/SDL/releases/download/release-2.32.6/SDL2-2.32.6.tar.gz |
| libX11 | 1.8.12 | MIT | https://www.x.org/releases/individual/lib/libX11-1.8.12.tar.xz |
| libX11 locales, xkeyboard-config | 1.8.12 | MIT | https://www.x.org/releases/individual/lib/libX11-1.8.12.tar.xz |
| libXau | 1.0.12 | MIT | https://www.x.org/releases/individual/lib/libXau-1.0.12.tar.xz |
| libXcomposite | 0.4.6 | MIT | https://www.x.org/releases/individual/lib/libXcomposite-0.4.6.tar.xz |
| libXcursor | 1.2.3 | MIT | https://www.x.org/releases/individual/lib/libXcursor-1.2.3.tar.xz |
| libXext | 1.3.6 | MIT | https://www.x.org/releases/individual/lib/libXext-1.3.6.tar.xz |
| libXfixes | 6.0.1 | MIT | https://www.x.org/releases/individual/lib/libXfixes-6.0.1.tar.xz |
| libXi | 1.8.2 | MIT | https://www.x.org/releases/individual/lib/libXi-1.8.2.tar.xz |
| libXrandr | 1.5.4 | MIT | https://www.x.org/releases/individual/lib/libXrandr-1.5.4.tar.xz |
| libXrender | 0.9.12 | MIT | https://www.x.org/releases/individual/lib/libXrender-0.9.12.tar.xz |
| libxcb | 1.17.0 | MIT | https://www.x.org/releases/individual/lib/libxcb-1.17.0.tar.xz |
| libdrm | 2.4.124 | MIT | https://dri.freedesktop.org/libdrm/libdrm-2.4.124.tar.xz |
| Vulkan-Loader | 1.4.315 | Apache-2.0 | https://github.com/KhronosGroup/Vulkan-Loader/archive/refs/tags/v1.4.315.tar.gz |
| libandroid-shmem | 0.7 | BSD-3-Clause | https://github.com/termux/libandroid-shmem/archive/refs/tags/v0.7.tar.gz |
| libandroid-sysv-semaphore (Termux) | 0.1 | BSD-2-Clause | https://github.com/termux/termux-packages/tree/master/packages/libandroid-sysv-semaphore |
| OpenH264 | 2.6.0 | BSD-2-Clause | https://github.com/cisco/openh264/archive/refs/tags/v2.6.0.tar.gz |
| FLAC | 1.5.0 | BSD-3-Clause | https://github.com/xiph/flac/releases/download/1.5.0/flac-1.5.0.tar.xz |
| libogg | 1.3.5 | BSD-3-Clause | https://downloads.xiph.org/releases/ogg/libogg-1.3.5.tar.xz |
| libvorbis | 1.3.7 | BSD-3-Clause | https://downloads.xiph.org/releases/vorbis/libvorbis-1.3.7.tar.xz |
| libtheora | 1.1.1 | BSD-3-Clause | https://downloads.xiph.org/releases/theora/libtheora-1.1.1.tar.xz |
| Opus | 1.5.2 | BSD-3-Clause | https://downloads.xiph.org/releases/opus/opus-1.5.2.tar.gz |
| libjpeg-turbo | 3.1.0 | IJG AND BSD-3-Clause | https://github.com/libjpeg-turbo/libjpeg-turbo/releases/download/3.1.0/libjpeg-turbo-3.1.0.tar.gz |
| libpng | 1.6.49 | libpng-2.0 | https://github.com/pnggroup/libpng/archive/refs/tags/v1.6.49.tar.gz |
| FreeType | 2.13.3 | FTL | https://download.savannah.gnu.org/releases/freetype/freetype-2.13.3.tar.xz |
| Fontconfig | 2.16.2 | MIT | https://gitlab.freedesktop.org/fontconfig/fontconfig/-/archive/2.16.2/fontconfig-2.16.2.tar.gz |
| DejaVu fonts | 2.37 | Bitstream-Vera | https://github.com/dejavu-fonts/dejavu-fonts/archive/refs/tags/version_2_37.tar.gz |
| Expat | 2.7.1 | MIT | https://github.com/libexpat/libexpat/releases/download/R_2_7_1/expat-2.7.1.tar.xz |
| libffi | 3.4.8 | MIT | https://github.com/libffi/libffi/releases/download/v3.4.8/libffi-3.4.8.tar.gz |
| PCRE2 | 10.45 | BSD-3-Clause | https://github.com/PCRE2Project/pcre2/releases/download/pcre2-10.45/pcre2-10.45.tar.bz2 |
| Brotli | 1.1.0 | MIT | https://github.com/google/brotli/archive/refs/tags/v1.1.0.tar.gz |
| bzip2 | 1.0.7 | bzip2-1.0.6 | https://sourceware.org/pub/bzip2/bzip2-1.0.7.tar.gz |
| zlib | 1.3.1.1 | Zlib | https://github.com/madler/zlib |
| Zstandard | 1.5.8 | BSD-3-Clause | https://github.com/facebook/zstd |
| LLVM libc++ (Android NDK) | NDK | Apache-2.0 WITH LLVM-exception | https://android.googlesource.com/toolchain/llvm-project |
| Mozilla CA list | 2025-05 | MPL-2.0 | https://curl.se/docs/caextract.html |

OpenH264 is built from source by others, so Cisco's patent licence for its own binaries does not cover it.

## Left out (user decision, 2026-12-22)

| Part | Reason |
|---|---|
| 18 Microsoft fonts | Microsoft, no right to redistribute |
| `lsteamclient*`, `steam.exe` | Valve code |
| `libutil_layer.so` | origin and licence unknown |
| FFmpeg, x264, x265 | GPL and patents; **some in-game videos may not play** |
| `notepad.exe` (AkelPad), MangoHud layer, vkBasalt, Turnip, winetricks and other tools | not needed |
