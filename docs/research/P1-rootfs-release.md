# P1 rootfs release artifacts

Run `scripts/make-rootfs-release.sh --arch arm64 --url-base https://HOST/PATH --out build/release` to produce `debian-trixie-arm64.tar.gz` and `rootfs-manifest.json`. `x86_64` is also supported and maps to the fetch script's `amd64` cache. The fetch step verifies or reuses its cached LXC download; the packer then sorts archive paths and fixes ownership, timestamps, and gzip headers to make the output reproducible.

The manifest contains the archive URL, SHA-256, release version, and compressed byte size. The app reads `url`, `sha256`, `version`, and `size`; the app uses size for a pre-download free-space check and as a download-progress fallback when the server omits `Content-Length`. The script extracts the finished archive with the native host extractor and checks `etc/os-release` and `bin/sh` before reporting elapsed milliseconds.

## Lite variant

Run with `--variant lite` to produce `debian-trixie-<arch>-lite.tar.gz`. It removes the contents of `usr/share/doc`, `usr/share/man`, and `usr/share/info`, non-English and non-C locale trees, apt cache and package-list contents, lintian/linda data, and i18n locale files other than the requested English transliteration tables. It keeps the directories and writes `etc/dpkg/dpkg.cfg.d/01-lodos-lite`; its dpkg path rules exclude docs, man pages, info pages, and locales from later package installs while including copyright files and English/C locales.

Measured from the cached arm64 Trixie rootfs: the full compressed archive was 138,693,366 bytes and lite was 76,526,509 bytes (55.2% of full, 44.8% smaller). Both variants use the same sorted tar metadata and `gzip -n -9` settings, so repeated lite builds produce the same SHA-256 for the same source rootfs.

## Publishing later

No upload is performed. When hosting is selected, upload the `.tar.gz` unchanged and set `--url-base` to its public directory. Review the generated manifest and intentionally copy its architecture entry into `android/app/src/main/assets/rootfs-manifest.json` as a separate release decision. Keep the archive SHA-256 unchanged during upload; verify it at the destination before publishing the manifest update.
