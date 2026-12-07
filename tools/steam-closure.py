#!/usr/bin/env python3
"""BFS closure over app.gamenative from SteamService/SteamUtils/PrefManager/db, stopping at CUT.
usage: steam-closure.py [--copy]   (--copy vendors the closure byte-identical into android/winlator)"""
import re, shutil, sys
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
UP = ROOT / "third_party/src/GameNative/app/src/main/java"
DEST = ROOT / "android/winlator/src/main/java"
ROOTS = ["app/gamenative/service/SteamService.kt", "app/gamenative/utils/SteamUtils.kt",
         "app/gamenative/PrefManager.kt", "app/gamenative/di/DatabaseModule.kt"]
ROOT_DIRS = ["app/gamenative/db"]
CUT = ["ui", "mods", "html5", "api", "powercontrol", "workshop", "billing", "statsgen", "store",
       "externaldisplay", "steamcontroller", "theme", "shadercache", "display", "neuralscale",
       "service.amazon", "service.epic", "service.gog", "service.ea", "service.ubisoft",
       "service.rockstar", "service.store", "utils.ContainerUtils", "utils.ContainerStorageManager", "MainActivity", "utils.PlayIntegrity", "ui.util.UiSoundCues", "service.SupportReplyWatchService", "ui.util.SnackbarManager", "PluviaApp",
       "SteamBootstrap", "CrashHandler"]
CUT_FILES = set()  # extra file-level cuts: rel paths
if Path(__file__).with_name("steam-closure.cut").exists():
    for l in Path(__file__).with_name("steam-closure.cut").read_text().split():
        CUT.append(l)

def pkg_of(rel): return ".".join(Path(rel).parent.parts)
ALLOW = ["statsgen", "api.ApiResult", "api.GameNativeApi", "ui.enums", "ui.data", "ui.util", "steamcontroller"]
def _m(fq, lst):
    return max([len(c) for c in lst if fq == "app.gamenative." + c or fq.startswith("app.gamenative." + c + ".")], default=-1)
def cut(fq): return _m(fq, CUT) > _m(fq, ALLOW)

files = {p.relative_to(UP).as_posix(): p for ext in ("kt", "java") for p in UP.rglob("*." + ext)}
decl = {}   # (pkg,name)->rel
bypkg = {}  # pkg -> {name: rel}
DECL = re.compile(r"^(?:(?:public|internal|data|sealed|enum|annotation|open|abstract|inline|suspend|const|value|tailrec|operator|infix|@\w+(?:\([^)]*\))?)\s+)*(?:class|object|interface|typealias|fun|val|var)\s+(?:<[^>]*>\s*)?(?:[\w<>?,. ]+\.)?(\w+)", re.M)
JDECL = re.compile(r"^(?:public\s+|final\s+|abstract\s+)*(?:class|interface|enum)\s+(\w+)", re.M)
for rel, p in files.items():
    t = p.read_text(errors="ignore")
    names = set(DECL.findall(t)) | set(JDECL.findall(t)) | {p.stem}
    for n in names:
        decl.setdefault((pkg_of(rel), n), rel)
        bypkg.setdefault(pkg_of(rel), {})[n] = rel

IMP = re.compile(r"^\s*import\s+(?:static\s+)?(app\.gamenative\.[\w.*]+)", re.M)
FQN = re.compile(r"(?<![\w.])(app\.gamenative\.[a-z]\w*(?:\.[A-Za-z_]\w*)+)")
IDENT = re.compile(r"\b[A-Za-z_]\w*\b")

def deps(rel):
    t = files[rel].read_text(errors="ignore")
    out, cuts = set(), set()
    for fq in IMP.findall(t):
        if fq.endswith(".*"):
            pk = fq[:-2]
            if cut(pk): cuts.add(fq); continue
            continue
        if cut(fq): cuts.add(fq); continue
        parts = fq.split(".")
        for i in range(len(parts) - 1, 1, -1):
            r = decl.get((".".join(parts[:i]), parts[i]))
            if r: out.add(r); break
        else:
            cuts.add(fq + " (unresolved)")
    for fq in FQN.findall(t):
        if re.search(r"^\s*import\s+" + re.escape(fq), t, re.M): continue
        if cut(fq): cuts.add(fq); continue
        parts = fq.split(".")
        for i in range(len(parts) - 1, 1, -1):
            r = decl.get((".".join(parts[:i]), parts[i]))
            if r: out.add(r); break
    pk = pkg_of(rel)
    ids = set(IDENT.findall(re.sub(r"^\s*(import|package) .*$", "", t, flags=re.M)))
    for n, r in bypkg.get(pk, {}).items():
        if r != rel and n in ids:
            if cut(pk + "." + n): cuts.add(pk + "." + n)
            else: out.add(r)
    return out, cuts

start = [r for r in ROOTS if r in files] + [r for r in files if any(r.startswith(d + "/") for d in ROOT_DIRS)]
seen, q, allcuts = set(), list(start), {}
while q:
    r = q.pop()
    if r in seen: continue
    if cut(pkg_of(r) + "." + Path(r).stem) and r not in start: continue
    seen.add(r)
    o, c = deps(r)
    for x in c: allcuts.setdefault(x, set()).add(r)
    q.extend(o - seen)

lines = sum(len(files[r].read_text(errors="ignore").splitlines()) for r in seen)
print(f"files={len(seen)} lines={lines}")
for r in sorted(seen): print("  ", r)
print("CUT symbols referenced:")
for c in sorted(allcuts): print("  ", c, "<-", ", ".join(sorted(Path(x).name for x in allcuts[c]))[:100])
if "--copy" in sys.argv:
    for r in seen:
        d = DEST / r; d.parent.mkdir(parents=True, exist_ok=True); shutil.copyfile(files[r], d)
