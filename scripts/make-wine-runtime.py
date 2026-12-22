#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Build the Windows game package (Wine, FEX, graphics layer, libraries) that the app downloads.

usage: make-wine-runtime.py [--sources]
Publishes nothing. Output: build/release/lodos-windows-games-arm64.tar.zst and its manifest entry.
--sources: first collect the licence files and the source archives that must be offered next to the package
(build/wine-runtime-sources). Needed once.
"""
import tempfile
import fnmatch
import hashlib
import json
import os
import re
import shutil
import subprocess
import sys

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
CACHE = f"{ROOT}/build/research"
WORK = f"{ROOT}/build/wine-runtime"
OUT = f"{ROOT}/build/release"
NAME = "lodos-windows-games-arm64.tar.zst"
SOURCES = "lodos-windows-games-sources.tar"
G = "gamenative-src/app/src/legacy/assets/graphics_driver"
INPUTS = {  # file: (sha256, url)
    "wcp/proton-11.0-2-arm64ec-20261120.wcp": ("9cda61b7e0688a60219a64d0a22a92d88097470d2a959129d9083678306f5ae8", "https://github.com/GameNative/proton-wine/releases/download/proton-11.0-2-20261120/proton-11.0-2-arm64ec.wcp"),
    "wcp/FEXCore-2611-gn-13.wcp": ("483c3050d28868fc22130e98cf9256e18425c602ed614e27cc24f89feb3d0968", "https://github.com/GameNative/FEX/releases/download/gn-13/FEXCore-2611-gn-13.wcp"),
    "imagefs/imagefs_bionic.txz": ("368db62bfc58b72c97e5169bda9aa64d4246f07964c447e27c79a065e7e9c48b", "https://downloads.gamenative.app/imagefs_bionic.txz"),
    f"{G}/wrapper-gamenative.tzst": ("5f2977cd35bc007a6bfc26d5bafac9b3ca193ea9a052ec5f2a57f918f4103bc6", None),
    f"{G}/extra_libs.tzst": ("6f4914c0fa005b167270f26a2f176ff9a851b741f9fe3b3f969459d93e4644bc", None),
}
# Valve code (built against the Steamworks SDK); LodOS runs Steam games without it (PROTON_DISABLE_LSTEAMCLIENT).
VALVE = re.compile(r"(^|/)(lib)?(lsteamclient|steamclient|steam_api|vrclient|openvr)[^/]*$|(^|/)steam\.exe$|gameoverlay", re.I)
GST = ("coreelements typefindfunctions playback app audioconvert audioresample audiorate volume videoconvertscale videorate "
       "videofilter autodetect isomp4 matroska avi asf ogg vorbis theora opus opusparse flac mpg123 wavparse audioparsers "
       "videoparsersbad mpegpsdemux mpegtsdemux deinterlace id3demux apetag rawparse subparse openh264 jpeg png gio multifile "
       "realmedia flv").split()
SYSTEM = {"libc.so", "libdl.so", "libm.so", "liblog.so", "libandroid.so", "libnativewindow.so"}


def die(msg):
    sys.exit(f"make-wine-runtime: {msg}")


def sha(path):
    with open(path, "rb") as f:
        return hashlib.file_digest(f, "sha256").hexdigest()


def fetch(rel):
    want, url = INPUTS[rel]
    path = f"{CACHE}/{rel}"
    if not os.path.isfile(path):
        if not url:
            die(f"missing {path}")
        os.makedirs(os.path.dirname(path), exist_ok=True)
        subprocess.run(["curl", "-fL", "--retry", "5", "-o", path + ".part", url], check=True)
        os.replace(path + ".part", path)
    if sha(path) != want:
        die(f"wrong hash: {path}")
    return path


def untar(rel, name):
    dst = f"{WORK}/in/{name}"
    os.makedirs(dst)
    subprocess.run(["tar", "--warning=no-unknown-keyword", "--exclude=._*", "-xf", fetch(rel), "-C", dst], check=True)
    return dst


def elf(path):
    if os.path.islink(path) or not os.path.isfile(path):
        return False
    with open(path, "rb") as f:
        return f.read(4) == b"\x7fELF"


def needed(path):
    out = subprocess.run(["readelf", "-dW", path], capture_output=True, text=True, check=True).stdout
    return re.findall(r"\(NEEDED\).*\[(.*)\]", out)


def copy(src, dst):
    os.makedirs(os.path.dirname(dst), exist_ok=True)
    if os.path.isdir(src):
        shutil.copytree(src, dst, symlinks=True, dirs_exist_ok=True)
    else:
        shutil.copy2(src, dst, follow_symlinks=False)


def walk(top):
    for d, dirs, files in os.walk(top):
        for f in files + [x for x in dirs if os.path.islink(os.path.join(d, x))]:
            yield os.path.join(d, f)


def build():
    shutil.rmtree(WORK, ignore_errors=True)
    pkg = f"{WORK}/pkg"
    proton = untar("wcp/proton-11.0-2-arm64ec-20261120.wcp", "proton")
    fex = untar("wcp/FEXCore-2611-gn-13.wcp", "fex")
    img = untar("imagefs/imagefs_bionic.txz", "img") + "/usr"
    wrap = untar(f"{G}/wrapper-gamenative.tzst", "wrap") + "/usr"
    extra = untar(f"{G}/extra_libs.tzst", "extra") + "/usr"
    usr = f"{pkg}/imagefs/usr"

    # Wine, without Valve's files and the import libraries that only a compiler needs
    for d in ("bin", "lib", "share"):
        copy(f"{proton}/{d}", f"{pkg}/wine/{d}")
    for f in list(walk(f"{pkg}/wine")):
        if VALVE.search(f) or f.endswith(".a"):
            os.unlink(f)
    copy(fex, f"{pkg}/contents/FEXCore/2611-gn-13")
    os.makedirs(f"{pkg}/imagefs/opt")
    os.symlink("../../wine", f"{pkg}/imagefs/opt/wine")

    # Libraries: only what Wine, the graphics layer and the chosen media plugins ask for
    lib = f"{img}/lib"
    shutil.copy2(f"{extra}/lib/libGL.so.1.5.0", lib)
    shutil.copy2(f"{extra}/lib/libglapi.so.0.0.0", lib)
    shutil.copy2(f"{extra}/lib/libbcn_layer.so", lib)
    for f in os.listdir(f"{wrap}/lib"):
        shutil.copy2(f"{wrap}/lib/{f}", lib)
    take = {f"{lib}/{f}" for f in os.listdir(f"{wrap}/lib")} | {f"{lib}/libbcn_layer.so", f"{lib}/libGL.so.1"}
    take |= {f"{lib}/gstreamer-1.0/libgst{g}.so" for g in GST}
    take |= {f"{lib}/alsa-lib/libasound_module_pcm_android_aserver.so", f"{img}/libexec/gstreamer-1.0/gst-plugin-scanner"}
    for f in walk(f"{pkg}/wine"):
        if elf(f):
            names = set(needed(f))
            with open(f, "rb") as h:  # Wine opens many libraries by name at run time
                names |= {n.decode() for n in re.findall(rb"lib[A-Za-z0-9_+-]+(?:-[0-9.]+)?\.so(?:\.[0-9]+)*", h.read())}
            take |= {f"{lib}/{n}" for n in names if os.path.exists(f"{lib}/{n}") and n not in SYSTEM and not n.startswith(("libav", "libsw"))}
    todo, done, missing = list(take), set(), set()
    while todo:
        f = todo.pop()
        if f in done:
            continue
        if not os.path.lexists(f):
            die(f"missing library {f}")
        done.add(f)
        if os.path.islink(f):
            todo.append(os.path.normpath(os.path.join(os.path.dirname(f), os.readlink(f))))
        elif elf(f):
            for n in needed(f):
                if n in SYSTEM:
                    continue
                (todo.append(f"{lib}/{n}") if os.path.lexists(f"{lib}/{n}") else missing.add((n, os.path.basename(f))))
    if missing:
        die(f"libraries not found: {sorted(missing)}")
    for f in done:
        copy(f, f"{usr}/{os.path.relpath(f, img)}")

    # Configuration, certificates, fonts (no Microsoft fonts: Android's own fonts cover the other scripts)
    for f in ("etc/fonts", "etc/alsa", "share/alsa", "share/X11", "share/fonts/truetype/dejavu", "etc/tls/cert.pem"):
        copy(f"{img}/{f}", f"{usr}/{f}")
    conf = f"{usr}/etc/fonts/fonts.conf"
    text = open(conf).read()
    text = re.sub(r"\t<dir>/data/data/.*?</dir>\n", "", text)
    text = text.replace('\t<dir prefix="xdg">fonts</dir>', '\t<dir prefix="relative">../../share/fonts</dir>\n\t<dir>/system/fonts</dir>\n\t<dir prefix="xdg">fonts</dir>', 1)
    if "/system/fonts" not in text or "/data/data" in text:
        die("fonts.conf was not adapted")
    os.chmod(conf, 0o644)
    open(conf, "w").write(text)
    copy(f"{wrap}/share/vulkan/icd.d", f"{usr}/share/vulkan/icd.d")
    copy(f"{extra}/share/vulkan/implicit_layer.d/libbcn_layer.json", f"{usr}/share/vulkan/implicit_layer.d/libbcn_layer.json")
    # The libraries look in usr/tmp for the sockets the app opens in tmp: one directory, as in the original image.
    os.makedirs(f"{usr}/tmp")
    for d in ("etc", "lib", "share", "tmp"):
        os.symlink(f"usr/{d}", f"{pkg}/imagefs/{d}")

    # Ready-made C: drive. Programs that are not Wine's own are replaced by Wine's copy or left out.
    home = f"{pkg}/imagefs/home/xuser"
    os.makedirs(home)
    subprocess.run(["tar", "--warning=no-unknown-keyword", "--exclude=._*", "-xf", f"{proton}/prefixPack.txz", "-C", home], check=True)
    win = f"{home}/.wine/drive_c/windows"
    for f in list(walk(f"{home}/.wine/drive_c")):
        if os.path.islink(f):
            continue
        if VALVE.search(f):
            os.unlink(f)
            continue
        own = f"{pkg}/wine/share/wine/nls/{os.path.basename(f)}"
        if f.endswith(".nls"):
            if not os.path.isfile(own):
                die(f"language table without a Wine copy: {f}")
            shutil.copyfile(own, f)
    shutil.copyfile(f"{pkg}/wine/lib/wine/aarch64-windows/notepad.exe", f"{win}/notepad.exe")
    dos = f"{home}/.wine/dosdevices"
    shutil.rmtree(dos)
    os.makedirs(dos)
    for n in ("drive_d", "drive_e"):
        os.makedirs(f"{home}/.wine/{n}", exist_ok=True)
    for name, target in (("c:", "../drive_c"), ("d:", "../drive_d"), ("e:", "../drive_e"), ("z:", "/")):
        os.symlink(target, f"{dos}/{name}")

    # Licence texts and the list of components
    lic = f"{pkg}/LICENSES"
    os.makedirs(lic)
    copy(f"{ROOT}/scripts/wine-runtime/components.tsv", f"{lic}/COMPONENTS.tsv")
    for name in sorted({r[0] for _, r in rows()} - SAME):
        f = re.sub(r"[^A-Za-z0-9.+-]+", "-", name).strip("-") + ".txt"
        if not os.path.isfile(f"{ROOT}/build/wine-runtime-licences/{f}"):
            die(f"licence file missing for {name}: run with --sources first")
        copy(f"{ROOT}/build/wine-runtime-licences/{f}", f"{lic}/{f}")
    for f in walk(pkg):
        if not os.path.islink(f):
            os.chmod(f, 0o755 if elf(f) else 0o644)
    return pkg


def rows():
    out = []
    for line in open(f"{ROOT}/scripts/wine-runtime/components.tsv"):
        if line.strip() and not line.startswith("#"):
            pat, *rest = line.rstrip("\n").split("\t")
            if len(rest) != 4:
                die(f"bad row: {line}")
            m = re.search(r"\{(.*)\}", pat)
            pats = [pat[:m.start()] + x + pat[m.end():] for x in m[1].split(",")] if m else [pat]
            out.append((pats, rest))
    return out


def audit(pkg):
    """Stop on anything that is Microsoft's, Valve's, or not in the component list."""
    table, bad, used = rows(), [], set()
    for f in walk(pkg):
        rel = os.path.relpath(f, pkg)
        row = next((i for i, (pats, _) in enumerate(table) if any(fnmatch.fnmatchcase(rel, p) for p in pats)), None)
        if row is None:
            bad.append(f"no licence row: {rel}")
            continue
        used.add(row)
        if VALVE.search(rel):
            bad.append(f"Valve: {rel}")
        if os.path.islink(f):
            continue
        with open(f, "rb") as h:
            data = h.read()
        if data[:2] == b"MZ" and rel.startswith(("wine/lib", "imagefs/home")) and b"Wine builtin DLL" not in data[:1024] and b"Wine placeholder DLL" not in data[:1024]:
            bad.append(f"Windows program that is not Wine's: {rel}")
        if rel.lower().endswith((".ttf", ".ttc", ".otf")) and re.search("Microsoft".encode("utf-16-be"), data) and not rel.startswith("wine/share/wine/fonts/"):
            bad.append(f"Microsoft font: {rel}")
    unused = [table[i][0][0] for i in range(len(table)) if i not in used]
    if bad:
        die("not allowed in the package:\n  " + "\n  ".join(bad[:60]))
    return unused


def main():
    if "--sources" in sys.argv:
        sources()
    pkg = build()
    unused = audit(pkg)
    print("rows without a file:", unused or "none")
    os.makedirs(OUT, exist_ok=True)
    source_bundle()
    dst = f"{OUT}/{NAME}"
    tar = subprocess.Popen(["tar", "--sort=name", "--owner=0", "--group=0", "--numeric-owner", "--mtime=@1", "-C", pkg, "-cf", "-", "."], stdout=subprocess.PIPE)
    subprocess.run(["zstd", "-q", "-f", "-T4", "-17", "--long=24", "-o", dst], stdin=tar.stdout, check=True)
    if tar.wait():
        die("tar failed")
    unpacked = sum(os.lstat(f).st_size for f in walk(pkg))
    entry = {"url": f"https://github.com/ApoBen/LodOS/releases/download/v0.1.0-pre-alpha/{NAME}", "sha256": sha(dst), "size": os.path.getsize(dst), "unpacked": unpacked, "version": "1"}
    for f in (f"{OUT}/windows-games.json", f"{ROOT}/android/app/src/main/assets/windows-games.json"):  # what the app accepts
        with open(f, "w") as h:
            json.dump(entry, h, indent=1)
    print(json.dumps(entry, indent=1))


# Licence files of components whose source row is not an archive
RAW = {
    "FEX-Emu": "https://raw.githubusercontent.com/GameNative/FEX/main/LICENSE",
    "bionic-vulkan-wrapper (Mesa fork)": "https://raw.githubusercontent.com/leegao/bionic-vulkan-wrapper/wrapper/docs/license.rst",
    "Mesa": "https://gitlab.freedesktop.org/mesa/mesa/-/raw/main/docs/license.rst",
    "libadrenotools": "https://raw.githubusercontent.com/bylaws/libadrenotools/master/LICENSE",
    "bcn_layer": "https://raw.githubusercontent.com/Pipetto-crypto/bcn_layer/main/LICENSE",
    "libandroid-sysv-semaphore (Termux)": "https://raw.githubusercontent.com/termux/termux-packages/master/packages/libandroid-sysv-semaphore/LICENSE",
    "android_alsa (Winlator)": "https://raw.githubusercontent.com/brunodev85/winlator/main/LICENSE",
    "zlib": "https://raw.githubusercontent.com/madler/zlib/develop/LICENSE",
    "Zstandard": "https://raw.githubusercontent.com/facebook/zstd/dev/LICENSE",
    "LLVM libc++ (Android NDK)": "https://raw.githubusercontent.com/llvm/llvm-project/main/libcxx/LICENSE.TXT",
    "Mozilla CA list": "https://www.mozilla.org/media/MPL/2.0/index.txt",
}
SAME = {"Wine prefix made by the same Wine", "link to the Wine folder", "link inside the package", "android_sysvshm, in the Wine tree", "android_alsa configuration (Winlator)", "licence texts and this list"}


def get(url, path):
    if os.path.isfile(path) and os.path.getsize(path):
        return True
    ok = subprocess.run(["curl", "-fsSL", "--retry", "3", "-m", "280", "-o", path + ".part", url]).returncode == 0
    if ok:
        os.replace(path + ".part", path)
    return ok


# Winlator's sound plugin (LGPL): only this folder of a large repository, last change of the folder
ALSA_COMMIT = "e3b22cf07b8742c9d239ecd760ae5aa056b55bc6"


def alsa_source(src):
    dst = f"{src}/android_alsa-Winlator-{ALSA_COMMIT}.tar.gz"
    if os.path.isfile(dst):
        return
    big = f"{ROOT}/build/winlator-{ALSA_COMMIT}.tar.gz"
    if not get(f"https://github.com/brunodev85/winlator/archive/{ALSA_COMMIT}.tar.gz", big):
        die("winlator source not collected")
    top = f"winlator-{ALSA_COMMIT}"
    tmp = tempfile.mkdtemp(dir=f"{ROOT}/build")
    subprocess.run(["tar", "-xf", big, "-C", tmp, f"{top}/android_alsa", f"{top}/LICENSE"], check=True)
    subprocess.run(["tar", "-czf", dst + ".part", "-C", tmp, top], check=True)
    os.replace(dst + ".part", dst)
    shutil.rmtree(tmp)


def source_bundle():
    """One file with the sources of everything in the package; it is published next to the package (LGPL)."""
    src = f"{ROOT}/build/wine-runtime-sources"
    alsa_source(src)
    names = [f"android_alsa-Winlator-{ALSA_COMMIT}.tar.gz"]
    for name, _, _, url in sorted({tuple(r) for _, r in rows()}):
        f = re.sub(r"[^A-Za-z0-9.+-]+", "-", name).strip("-") + "-" + os.path.basename(url)
        if name in SAME or name in RAW and not os.path.isfile(f"{src}/{f}"):
            continue
        if not os.path.isfile(f"{src}/{f}"):
            die(f"source archive missing for {name}: run with --sources first")
        names.append(f)
    dst = f"{OUT}/{SOURCES}"
    subprocess.run(["tar", "--sort=name", "--owner=0", "--group=0", "--numeric-owner", "--mtime=@1", "-cf", dst,
                    "-C", f"{ROOT}/scripts/wine-runtime", "components.tsv", "-C", src, *names], check=True)
    print(f"sources: {len(names)} archives, {os.path.getsize(dst)} bytes, sha256 {sha(dst)}")


def sources():
    """Collect the source archives and the licence file of every component."""
    from concurrent.futures import ThreadPoolExecutor
    src, lic = f"{ROOT}/build/wine-runtime-sources", f"{ROOT}/build/wine-runtime-licences"
    os.makedirs(src, exist_ok=True)
    os.makedirs(lic, exist_ok=True)

    def one(row):
        name, _, _, url = row
        safe = re.sub(r"[^A-Za-z0-9.+-]+", "-", name).strip("-")
        if name in SAME:
            return None
        if name in RAW:
            return None if get(RAW[name], f"{lic}/{safe}.txt") else f"{name}: {RAW[name]}"
        path = f"{src}/{safe}-{os.path.basename(url)}"
        if not get(url, path):
            return f"{name}: {url}"
        names = subprocess.run(["tar", "-tf", path], capture_output=True, text=True).stdout.split("\n")
        if name == "libdrm":  # its licence stands only at the top of the source files
            names = [n for n in names if n.endswith("/xf86drm.c")]
            text = subprocess.run(["tar", "-xOf", path, names[0]], capture_output=True).stdout.split(b"*/")[1] + b"*/\n"
            with open(f"{lic}/{safe}.txt", "wb") as f:
                f.write(text.lstrip())
            return None
        found = [n for n in names if n.count("/") <= 2 and re.match(r"(licen[cs]e|copying|copyright|ftl)", os.path.basename(n), re.I) and not n.endswith("/")]
        text = b"".join(b"==== " + os.path.basename(n).encode() + b"\n" + subprocess.run(["tar", "-xOf", path, n], capture_output=True).stdout + b"\n" for n in found)
        if not text.strip():
            return f"{name}: no licence file in the archive"
        with open(f"{lic}/{safe}.txt", "wb") as f:
            f.write(text)
        return None

    with ThreadPoolExecutor(6) as pool:
        failed = [x for x in pool.map(one, sorted({tuple(r) for _, r in rows()})) if x]
    print("licence files:", len(os.listdir(lic)), " source archives:", len(os.listdir(src)))
    if failed:
        die("not collected:\n  " + "\n  ".join(failed))


main()
