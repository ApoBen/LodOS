# CPU optical-flow reference

This standalone C11 library estimates a dense-by-block motion field from two tightly packed RGBA8 frames. It converts to luma, builds half-, quarter-, and eighth-resolution images, performs 8x8 SAD block matching at eighth resolution (radius 8), then refines at quarter resolution. A parabolic fit gives subpixel quarter-resolution displacement, returned in full-resolution pixels. Confidence combines best-versus-runner-up SAD separation, absolute fit, and forward/backward consistency.

The implementation is original LodOS reference code, intended for deterministic comparison with a later GPU implementation. It has no Vulkan or GPU dependency. Limitations include integer block coverage, repetitive textures, large motion outside the search radius, thin structures, occlusions, and sensitivity to luma/noise changes. Confidence is a heuristic, not a probability. The AMD FidelityFX overview is useful algorithm context: https://gpuopen.com/fidelityfx-super-resolution-3/; no FidelityFX source is copied here.

The code is available under the MIT License; see the accompanying LICENSE file.

Build and run from the repository root:

```sh
cmake -S native/lodos-fg/flow -B build/lodos-fg-flow -DCMAKE_BUILD_TYPE=Release
cmake --build build/lodos-fg-flow
build/lodos-fg-flow/test_flow
```
