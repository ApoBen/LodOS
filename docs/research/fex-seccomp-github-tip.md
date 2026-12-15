# GitHub tip (RinZ27, ~2026-12-11): FEX / Proton under Android seccomp
Summary of a reply on our GitHub issue; ideas to try after the break, not verified here.
- ARM64EC/WoW64 FEX (libarm64ecfex.dll + libwow64fex.dll) in native arm64 Wine (Hangover / Proton ARM64): FEX only translates code; syscalls come from native ntdll, so seccomp barely matters. Best path (matches S4-wine.md).
- FEXInterpreter in proot + trixie: trouble spots = SysV IPC (we emulate, T011), clone3 (proot should return -ENOSYS, not SIGSYS), rseq (GLIBC_TUNABLES=glibc.pthread.rseq=0), io_uring_setup/keyctl, guest seccomp()/PR_SET_SECCOMP vs proot tracing.
- Proton: pressure-vessel (srt-bwrap) cannot run without userns/setuid bwrap -> skip it, run `proton run <exe>` directly on our rootfs (STEAM_COMPAT_DATA_PATH, STEAM_COMPAT_CLIENT_INSTALL_PATH), ideally an ARM64EC Proton build.
  Breaks without the container: SONAME mismatches (install Debian libs or add Sniper lib dirs minus glibc/ld-linux to LD_LIBRARY_PATH); CEF sandbox in steamwebhelper/launchers (--no-sandbox / STEAM_DISABLE_BROWSER_SANDBOX=1).
TODO: check which of these LodOS already does (tawcroot clone3/rseq handling, Steam launch path).
