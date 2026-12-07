URL=https://downloads.gamenative.app/imagefs_bionic.txz
FILE=build/research/imagefs/imagefs_bionic.txz
SHA256=368db62bfc58b72c97e5169bda9aa64d4246f07964c447e27c79a065e7e9c48b
LICENSE=Ubuntu Bionic userspace with per-package licenses; no archive-wide license file (examples: usr/share/doc/lzo/COPYING, usr/share/doc/pcre2/COPYING); GameNative source LICENSE is GPL-3.0 but does not establish the archive's license.
PROPRIETARY=none of T439's named components found by archive path scan (libredirect, steambootstrap, kgslshim, *host-*.tzst, xr_unixbridge); archive is a multi-package userspace, not independently license-audited.
HOW_GN_INSTALLS=SteamService.kt:2444-2452 downloads filename from downloads.gamenative.app with R2 fallback; SteamService.kt:2486-2489 selects imagefs_bionic.txz for BIONIC. ImageFsInstaller.java:134-171 extracts it to rootDir when present in app filesDir (assets take precedence).

Archive top-level entries (tar -tJf | head): bin, etc, home/, lib, opt/, share, storage/, tmp, usr/, var.
Observed archive size: 183506500 bytes. Both GameNative's primary URL and fallback returned HTTP 200; GitHub GameNative releases do not list this archive as a release asset. Winlator release check returned APK assets only.
