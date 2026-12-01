# systemd-user-shim patches

- Upstream: https://github.com/glaulher/systemd-user-shim
- Pinned commit: `de32c7883fbc8a22c07085bdcad0e20000c4b156` (main, "adopt GPL-3.0")
- License: GPL-3.0-or-later

## 0001-dbus-add-StartTransientUnit-scope-stub-and-SetEnviro.patch

What: Adds `org.freedesktop.systemd1.Manager.StartTransientUnit` as a stub that accepts only `.scope` units, spawns no process, and emits `JobRemoved` with result `done`. Adds `SetEnvironment(as)` which validates each `KEY=VALUE` assignment (non-empty key) and stores the pairs on the manager. Stored variables are not yet applied to spawned units.
Why: Both methods are part of the systemd1 Manager interface that session clients use but the shim lacked (docs/research/systemd1-dbus-shim.md §5, T-B). Not yet reproduced against a real GNOME/Flatpak session; that is T-C.
Test: `cargo test` in the pinned tree: existing tests pass, plus `test_parse_assignment` (split on first `=`, empty value allowed, rejects missing or empty key) and `test_manager_environment_starts_empty`.
Upstreamable: yes; the methods are part of the public systemd1 Manager API and the Open items before upstreaming: applying the manager environment to spawned services, and tracking transient scopes so `GetUnit` reports them.
