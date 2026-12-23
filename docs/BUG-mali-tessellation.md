# Bug: surfaces disappear with tessellation on Mali (open)

- Seen: phone (Mali, Arm driver through the Vulkan wrapper), Unigine Heaven 4.0, DX11, 1280x720, high quality, DXVK 1.10.3-async, 2026-12-23.
- What happens: with tessellation on, single pictures lack the stone surfaces (flat blue where they should be), the next picture is right again. It looks like flicker or like the picture going back.
- How often (50 s of the gate, tunnel and castle yard scenes, one run each):

| Tessellation | Changed | Pictures with missing surfaces | fps |
|---|---|---|---|
| off | - | 0 of 1335 | 28.7 |
| normal | - | 38 of 565 | 14.6 |
| normal | DXVK_ASYNC=0 | 28 of 484 | 10.5 |
| normal | d3d11.invariantPosition | 25 of 578 | 13.8 |
| normal | d3d11.cachedDynamicResources = a | 33 of 585 | 15.2 |
| normal | dxgi.numBackBuffers = 4 | 39 of 603 | 16.2 |
| normal | BC textures decoded in software | 40 of 594 | 15.4 |

- None of the five changes fixes it. The bad pictures have no regular distance. No GPU fault was logged in these runs.
- Not known: whether the driver, the wrapper or DXVK is at fault; other games; DXVK 2.6.1 with these exact settings.
- Way around: turn tessellation off in the game.
- Test trap: `am --esa` keeps the backslash of an escaped comma. Runs started that way had tessellation on although it was meant to be off; only those showed GPU faults (GROUP_ERROR_FATAL) and 2 s freezes.
