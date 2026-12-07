# GameNative default ARM64EC runtime packages

Pinned source: `build/research/gamenative-src` at `f674209e7dc2130f4f1495d51a1d7cb7da7550b1`.
The device-specific defaults below are GameNative's Bionic defaults for Mali (the non-Adreno branch).

WINE_URL=https://downloads.gamenative.app/proton-11.0-2-arm64ec-13.wcp
WINE_FILE=build/research/wcp/proton-11.0-2-arm64ec-13.wcp
WINE_SHA256=2c53d73c0e2f762d39a1421e62c0ba1b4beda8c60b4af5253512edb7525918ad
WINE_LICENSE=Proton/Wine aggregate; mixed licensing (Proton BSD-3-Clause, Wine LGPL-2.1-or-later, bundled components retain their own terms); archive has no top-level license file.
WINE_PROPRIETARY=Archive path scan found no libredirect, steambootstrap, kgslshim, or *host-*.tzst paths; this is not a full binary/provenance audit.

DXVK_URL=https://downloads.gamenative.app/dxwrapper/dxvk-async-1.10.3.tzst
DXVK_FILE=build/research/wcp/dxvk-async-1.10.3.tzst
DXVK_SHA256=6c60805d22386b623eb87255e9f7b97759e3df69924f707cd8516f27945bab6e
DXVK_LICENSE=DXVK upstream zlib license; async patch provenance/license is not specified in GameNative's asset manifest or archive (no top-level license file).
DXVK_PROPRIETARY=Archive path scan found no libredirect, steambootstrap, kgslshim, or *host-*.tzst paths; this is not a full binary/provenance audit.

FEX_URL=https://downloads.gamenative.app/FEXCore-2611-gn-13.wcp
FEX_FILE=build/research/wcp/FEXCore-2611-gn-13.wcp
FEX_SHA256=483c3050d28868fc22130e98cf9256e18425c602ed614e27cc24f89feb3d0968
FEX_LICENSE=FEX upstream license (MIT); archive has no top-level license file.
FEX_PROPRIETARY=Archive path scan found no libredirect, steambootstrap, kgslshim, or *host-*.tzst paths; this is not a full binary/provenance audit.

LICENSE=Per-component licensing is above; Proton is a mixed-license bundle and the archives do not carry top-level license files.
PROPRIETARY=The three archive path scans found none of libredirect, steambootstrap, kgslshim, or *host-*.tzst. This filename scan does not establish binary provenance.
DEFAULT_SRC=build/research/gamenative-src/app/src/main/java/app/gamenative/utils/ContainerUtils.kt:76 (Proton); ContainerUtils.kt:127 (Mali/non-Adreno DXVK); com/winlator/core/DefaultVersion.java:11 (FEXCore version); com/winlator/container/Container.java:48 (default emulator)
HOW_GN_INSTALLS=ContainerFilesDownloader.kt fetches container pattern files; component archives use the component manifest/profile flow. ContentsManager imports WINE/PROTON profiles under files/imagefs_shared/proton/<name>-<versionCode> and ImageFsInstaller links the selected version at imagefs/opt/<protonVersion>; DXVK installs through its ContentProfile target mappings; FEXCore is applied to active Windows system32 via BionicProgramLauncherComponent. New containers default to FEXCore (Container.java:48), so Box64 is not selected as the emulator despite DefaultVersion.java:10 defining its version.
