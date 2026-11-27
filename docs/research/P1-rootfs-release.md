# P1 rootfs release artifacts

Run `scripts/make-rootfs-release.sh --arch arm64 --url-base https://HOST/PATH --out build/release` to produce `debian-trixie-arm64.tar.gz` and `rootfs-manifest.json`. `x86_64` is also supported and maps to the fetch script's `amd64` cache. The fetch step verifies or reuses its cached LXC download; the packer then sorts archive paths and fixes ownership, timestamps, and gzip headers to make the output reproducible.

The manifest contains the archive URL, SHA-256, release version, and compressed byte size. The app reads `url`, `sha256`, `version`, and `size`; the app uses size for a pre-download free-space check and as a download-progress fallback when the server omits `Content-Length`. The script extracts the finished archive with the native host extractor and checks `etc/os-release` and `bin/sh` before reporting elapsed milliseconds.

## Publishing later

No upload is performed. When hosting is selected, upload the `.tar.gz` unchanged and set `--url-base` to its public directory. Review the generated manifest and intentionally copy its architecture entry into `android/app/src/main/assets/rootfs-manifest.json` as a separate release decision. Keep the archive SHA-256 unchanged during upload; verify it at the destination before publishing the manifest update.
