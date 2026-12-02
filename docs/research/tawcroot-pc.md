# tawcroot vs proot on the PC x86_64 rootfs

Measurements use five runs per timing case; values are medians in milliseconds. Both backends ran from `/` against an absolute rootfs path. Proot used `-0 -r <rootfs> -b /dev -b /proc`; tawcroot used `-r <rootfs> --`.

The prepared rootfs has a mode-000 `/tmp/lodos-gpu` entry that the unprivileged runner cannot copy. The benchmark copied the rest of the throwaway rootfs and this unrelated scratch path was not used by the probes.

## Compat

| Case | proot | tawcroot | Notes |
|---|---|---|---|
| `/bin/true` | PASS | PASS | |
| `sh -c pwd` | PASS | PASS | |
| bash 2,000-iteration loop | PASS | PASS | |
| recursive `/usr/share` listing | PASS | PASS | |
| `dpkg -l | wc -l` | PASS | PASS | |
| `apt-get -s install hello` | PASS | PASS | |
| Python `os.getuid()` | PASS | PASS | |
| `fc-list | wc -l` | PASS | PASS | |
| symlink and hardlink create/remove in `/tmp` | PASS | PASS | |
| `id -u` | PASS (0) | PASS | Proot's `-0` reports guest uid 0. |

## Timing

Ratio is proot median divided by tawcroot median; values above 1 mean tawcroot was faster in this run.

| Case | proot median (ms) | tawcroot median (ms) | Ratio |
|---|---:|---:|---:|
| `dpkg -l` | 12 | 10 | 1.20x |
| `ls -R /usr/share` | 152 | 97 | 1.57x |
| `python3 -c pass` | 12 | 10 | 1.20x |
| `find /usr/lib -name '*.so*' | wc -l` | 70 | 52 | 1.35x |

## VERDICT

Viable as an opt-in for PC guest CLI work: all tested commands pass and tawcroot is faster in these four medians; no tested failure blocks adoption for this scope.
