# Wine PE-image exec under Android W^X: wxtest result (T279)

Checked 2026-12-02 on the POCO X7 Pro (`org.lodos.app` installed, not rooted). Binary: `native/wxtest/wxtest.c`, built by `scripts/build-wxtest.sh` (NDK r30, API 29, PIE, aarch64).

## Method

- Binary pushed to `/data/local/tmp/lodos/wxtest`, then copied with `run-as org.lodos.app` into `files/` and executed there.
- `run-as` gives the app uid (`UID 10316`, same as the app). The SELinux domain is `u:r:runas_app`, not the app's `u:r:untrusted_app`. The shell uid result is not used.
- AVC lines read with `adb logcat -d -b all`.

## Result

```
UID 10316
CASE a=EACCES
CASE b=ok ret=42
CASE c=ok ret=42
CASE d=ok ret=42
CASE e=EACCES
```

| Case | Mapping | Result |
|------|---------|--------|
| a | file in app data, MAP_PRIVATE RW, written (COW), then mprotect RX | EACCES |
| b | file in app data, mmap PROT_READ\|PROT_EXEC directly, no writes | ok |
| c | anonymous RWX | ok |
| d | anonymous RW, written, then mprotect RX | ok |
| e | memfd, MAP_PRIVATE RW, written (COW), then mprotect RX | EACCES |

AVC (`logcat`), only denial for this test:

```
avc: denied { execmod } for comm="wxtest" path="/data/user/0/org.lodos.app/files/wx_a.bin"
  scontext=u:r:runas_app:s0:c60,c257,c512,c768 tcontext=u:object_r:app_data_file:s0 tclass=file permissive=0
```

Case e failed with EACCES but no AVC line for it was captured. Cause not identified: the denial may have been suppressed by the AVC cache, or the failure may come from another call. Treat e as unexplained.

Notes:
- The first run hit SIGILL in case c. It was an icache sync issue, fixed with `__builtin___clear_cache` before mprotect. The reported results come from the fixed build.
- The kernel logs a denial once per AVC cache entry, so repeated runs may show no new AVC lines.
- Running as `untrusted_app` was not tested. The `runas_app` domain differs, so the policy result may differ for the real app domain.

## Conclusion

File-backed private writes followed by PROT_EXEC are denied (`execmod`, case a). Anonymous RWX and anonymous RW→RX work (cases c, d), and a read-only file exec mapping works (case b). This matches the T277 hypothesis: Wine's PE-image path (write relocations, then mprotect RX on a file-backed section) hits execmod.

Next step: patch the Wine image mapping to copy relocated sections into anonymous memory on mprotect EACCES (T277 option 1). Before that, repeat case a in the real `untrusted_app` domain (for example, from the app's own process) to confirm the same denial.

VERDICT: execmod-confirmed
