# Steam game compatibility (T469)

Per game, reasons only; the pipeline itself is general (see scripts/phone-steam-load-test.sh).
Status values: `ok` (all pipeline checks pass), `game-bug` (fails inside the game's own logic), `open` (not diagnosed).

| game | appid | status | reason |
|---|---|---|---|
| Blasphemous | 774361 | open | Reaches title and in-game frames on phone. Unity Mono: after "press any key" a managed NullReferenceException in Resources.Load (LevelManager.AllPreInitialized) leaves the legal screen (a1). Image R/B channels swapped (pipeline, not game). |
| Don't Starve Together | 322330 | open | Reaches title, then static screen after the title (a3). Exe picked is the client (dontstarve_steam_x64.exe). |
| Alien: Isolation | 214490 | open | Not yet measured with the T469 pipeline. |

Pipeline-level open issues (apply to all games):
- COLORS_OK = scripts/phone-colortest.sh (pure-red DX11 test). Baseline a9 (before wlroots rebuild): phase1 (R8G8B8A8 swapchain) 255,0,0 OK; phase2 (after ResizeBuffers to B8G8R8A8) 0,0,255 = R/B swapped. Fix a8 (wsi_ahb_swap.c) must be deployed by scripts/phone-wlroots-build.sh.
