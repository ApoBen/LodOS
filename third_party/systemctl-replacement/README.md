# docker-systemctl-replacement (vendored)

Upstream: https://github.com/gdraheim/docker-systemctl-replacement
Pinned commit: `15a2509551306789afbba32a47360365355a9bc4` (tag `v1.7.1311`, 2026-08-02)
Vendored file: `systemctl3.py` (from upstream `files/docker/systemctl3.py`), sha256
`57f9cdb22493bc74b06e125230c2009967bf6d16a7d52913fa7e9cf2e5c920de`
License: EUPL-1.2 (see `LICENSE`), GPL-3.0-compatible

Role: guest `systemctl` shim (T285) for packaged system/user units when the guest
runs without systemd PID1 (proot). Installed by `scripts/install-systemctl-shim.sh`
to `<rootfs>/usr/local/bin/systemctl`.

Requires `python3` in the guest (`python3-minimal`; already part of the
`scripts/guest-setup.sh` `PKGS` list).

Update: run `scripts/fetch-systemctl-shim.sh` with the new pin/sha256, then bump the
two values above.
