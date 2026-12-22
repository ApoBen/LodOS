# gbe_fork binaries in LodOS

LodOS ships `steam_api.dll` and `steam_api64.dll`, and downloads `experimental-drm-*.tzst` (`steamclient*.dll`, `steamclient_loader_*.exe`, `GameOverlayRenderer*.dll`, `StubDRM64.dll`) when a Steam game needs it.
They are unmodified builds of gbe_fork, a fork of the Goldberg Steam emulator, under the GNU Lesser General Public License version 3 (`LGPL-3.0.txt`, which supplements the GNU GPL version 3 in LodOS's `LICENSE`).

- Source code: https://github.com/Detanup01/gbe_fork
- Original project: https://gitlab.com/Mr_Goldberg/goldberg_emulator

You may replace these files with your own build: they are separate DLLs that the game loads at run time.
