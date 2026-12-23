# dx12test

First DirectX 12 step: device, feature report, turning triangle for 25 s. Result in `dx12test.log` next to the exe.
Start it through the Game Center bridge with `vkd3dVersion=2.14.1`.

Tab S9 Ultra (Adreno 740), 2026-12-23, vkd3d-proton 2.14.1, 1280x720, 60 limit, one run each:

| Driver | DXVK (dxgi) | Result |
|---|---|---|
| Turnip 26.2.5 | 2.6.1-gplasync | 60 fps, feature level 12_1, shader model 6.0 |
| Qualcomm 0676.77.1 | 2.6.1-gplasync | 60 fps, feature level 12_1, shader model 6.0 |
| Turnip 26.2.5 | async-1.10.3 | no swapchain (0x887a0004) |
