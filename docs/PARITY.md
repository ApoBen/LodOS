# Laptop parity

Parity = the **same static binary** (busybox-static from the guest rootfs) timed natively on the
device (host) and inside the LodOS guest (proot). `ratio = host_s / guest_s`, best of 3.
**1.00 = laptop-equivalent** (guest as fast as native); lower = guest overhead.
Script: `scripts/parity-bench.sh <pc|phone|tablet>`.

## CPU / OS tables

| device | table | cpu1 | cpuN | fs | spawn |
|---|---|---|---|---|---|
| PC (reference) | [pc-20261201.tsv](parity/pc-20261201.tsv) | 1.01 | 0.98 | 0.17 | 0.50 |
| phone (POCO X7 Pro) | [phone-20261201.tsv](parity/phone-20261201.tsv) | 0.96 | 0.97 | 0.03 | 0.25 |
| tablet | [tablet-20261201.tsv](parity/tablet-20261201.tsv) | 0.64 | 0.66 | 0.01 | 0.31 |

Reading per metric:
- **cpu1** (single-thread dd|sha256sum): pure userspace, should be ~1.00. Phone 0.96 = parity.
- **cpuN** (one job per core): same, multi-core; ~1.00 expected. Phone 0.97 = parity.
- **fs** (5000 small files + tar c/x): dominated by proot path translation per syscall (ptrace). Biggest gap (phone 0.03).
- **spawn** (2000 exec of `true`): proot exec/ptrace overhead per process start (phone 0.25).
- Tablet cpu 0.64 is likely a frequency/scheduling artifact on that run, not proot (proot does not intercept pure compute); re-measure.

## GPU (not rerun; cited)

- phone, PanVK-G720 + zink, glesprobe `--bench 600` (1280x720, 8 blended quads/frame):
  985-1187 fps, 7262-8751 Mpix/s — `docs/research/panvk-kbase.md`.
- tablet, zink over Turnip (Adreno 740): glesprobe bench 1077 fps / 7940 Mpix/s; glmark2 score 230
  (1280x720 off-screen) — `docs/research/turnip-tablet.md`.
- PC reference glmark2 (Arc A750, 1280x720): native iris 4754, zink 3691 — `docs/research/glmark2-compare.md`.

## Hard limits — not reachable without root

Rootless proot cannot reach these; parity here is not possible without root:
real systemd (PID 1); flatpak/snap/docker/podman (no user namespaces); kernel anticheat;
VA-API hardware video decode; raw sockets, ports <1024, VPN, kernel modules; direct USB/Bluetooth;
16K-page devices are problematic (future).
