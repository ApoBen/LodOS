# PanVK (Mali) driver in LodOS

`assets/panvk/libvulkan_panfrost.so` is built by `scripts/build-panvk-kbase-glibc.sh` from:

- Mesa `5a07217f034b3e50d8c7c7794f97a2df1742613b` (https://gitlab.freedesktop.org/mesa/mesa), MIT and similar per file.
- The kbase series of https://github.com/zenithblue-oss/panvk-kbase-android at `cf70e02b918e1864cbcd746a7fefa57b96c673ce`. Its patches keep Mesa's licence; `kbase_kmod.c` and `kbase_kmod.h` are MIT, Copyright 2026 Collabora, Ltd. Its Arm kbase UAPI headers are `GPL-2.0 WITH Linux-syscall-note`, Copyright ARM Limited (`GPL-2.0.txt`, `Linux-syscall-note.txt`).
- LodOS patches in `patches/panvk-kbase/`.

## MIT License text

Permission is hereby granted, free of charge, to any person obtaining a copy
of this software and associated documentation files in this repository's
scaffolding (scripts, profiles, packaging, tests and docs, excluding upstream
Mesa sources and derivations noted in NOTICE.md), to deal in the Software
without restriction, including without limitation the rights to use, copy,
modify, merge, publish, distribute, sublicense, and/or sell copies of the
Software, and to permit persons to whom the Software is furnished to do so,
subject to the following conditions:

The above copyright notice and this permission notice shall be included in all
copies or substantial portions of the Software.

THE SOFTWARE IS PROVIDED "AS IS", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR
IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY,
FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE
AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER
LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM,
OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE
SOFTWARE.
