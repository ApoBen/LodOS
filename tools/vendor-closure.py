#!/usr/bin/env python3
"""Copy the app.gamenative source closure referenced by vendored com.winlator."""
from pathlib import Path
import re
import shutil

if __name__ != "__main__":
    # Only run main logic when script is executed, not when imported
    raise SystemExit

ROOT = Path(__file__).resolve().parents[1]
UPSTREAM = ROOT / "build/research/gamenative-src/app/src/main/java"
DEST = ROOT / "android/winlator/src/main/java"
WINLATOR = DEST / "com/winlator"
HOST_FILES = {"app/gamenative/BuildConfig.kt", "app/gamenative/PluviaApp.kt",
              "app/gamenative/neuralscale/NeuralscaleSettings.kt"}
CUT_PREFIXES = (
    "app.gamenative.utils.SteamUtils",
    "app.gamenative.service.download", "app.gamenative.service.amazon",
    "app.gamenative.service.ea", "app.gamenative.service.gog",
    "app.gamenative.service.epic", "app.gamenative.service.steam",
    "app.gamenative.html5", "app.gamenative.billing", "app.gamenative.workshop",
    "app.gamenative.api", "app.gamenative.steamcontroller",
    "app.gamenative.ui.screen", "app.gamenative.ui.component",
    "app.gamenative.ui.model",
)

# Make reruns deterministic while retaining the small, pre-existing LodOS host hooks.
for path in (DEST / "app/gamenative").rglob("*"):
    if path.is_file() and path.suffix in (".java", ".kt") and path.relative_to(DEST).as_posix() not in HOST_FILES:
        path.unlink()
for path in sorted((p for p in (DEST / "app/gamenative").rglob("*") if p.is_dir()),
                   key=lambda p: len(p.parts), reverse=True):
    try:
        path.rmdir()
    except OSError:
        pass

sources = {}
for path in UPSTREAM.rglob("*.java"):
    sources[path.relative_to(UPSTREAM).with_suffix("").as_posix().replace("/", ".")] = path
for path in UPSTREAM.rglob("*.kt"):
    sources[path.relative_to(UPSTREAM).with_suffix("").as_posix().replace("/", ".")] = path
declarations = {}
for fqcn, path in sources.items():
    source = path.read_text(errors="ignore")
    for name in re.findall(r"\b(?:class|interface|object|enum\s+class|fun)\s+([A-Za-z_][A-Za-z0-9_]*)", source):
        declarations.setdefault((fqcn.rpartition(".")[0], name), []).append(fqcn)

roots = set()
for path in WINLATOR.rglob("*"):
    if path.suffix not in (".java", ".kt"):
        continue
    text = path.read_text(errors="ignore")
    roots.update(re.findall(r"\bimport\s+(?:static\s+)?(app\.gamenative\.[\w.]+)", text))

closure = set()
pending = list(roots)
stubs = {"app.gamenative.MainActivity", "app.gamenative.PluviaApp",
         "app.gamenative.PrefManager", "app.gamenative.CrashHandler",
         "app.gamenative.service.SteamService", "app.gamenative.ui.screen.auth.EpicOAuthActivity"}

def cut(fqcn):
    return fqcn in stubs or any(fqcn == prefix or fqcn.startswith(prefix + ".") for prefix in CUT_PREFIXES)

while pending:
    fqcn = pending.pop()
    if fqcn in closure or fqcn not in sources or cut(fqcn):
        continue
    closure.add(fqcn)
    path = sources[fqcn]
    text = path.read_text(errors="ignore")
    if re.search(r"\bimport\s+`?in`?\.dragonbra\.", text):
        closure.remove(fqcn)
        continue
    imports = re.findall(r"\bimport\s+(?:static\s+)?(app\.gamenative\.[\w.]+)", text)
    for imported in imports:
        if imported in sources:
            pending.append(imported)
    imported_packages = [item[:-2] for item in imports if item.endswith(".*")]
    names = set(re.findall(r"\b[A-Z][A-Za-z0-9_]*\b", text))
    package = fqcn.rpartition(".")[0]
    pending.extend(candidate for candidate in sources
                   if candidate.startswith(package + ".") and
                   candidate.rpartition(".")[0] == package and
                   candidate.rsplit(".", 1)[-1] in names)
    pending.extend(candidate for (decl_package, name), candidates in declarations.items()
                   if decl_package == package and name in names for candidate in candidates)
    for imported_package in imported_packages:
        pending.extend(candidate for candidate in sources
                       if candidate.rpartition(".")[0] == imported_package and
                       candidate.rsplit(".", 1)[-1] in names)

for fqcn in sorted(closure):
    source = sources[fqcn]
    relative = source.relative_to(UPSTREAM)
    target = DEST / relative
    # Proprietary/download and UI/service roots are deliberately left for explicit stubs.
    if (any(fqcn == prefix or fqcn.startswith(prefix + ".") for prefix in CUT_PREFIXES if prefix.startswith("app.gamenative.ui.")) or
        fqcn.startswith("app.gamenative.service.SteamService") or
        "/javasteam/" in f"/{relative.as_posix()}" or
        fqcn in stubs or
        relative.as_posix() == "app/gamenative/neuralscale/NeuralscaleSettings.kt"):
        continue
    target.parent.mkdir(parents=True, exist_ok=True)
    shutil.copyfile(source, target)

print(f"CLOSURE_FILES={len(closure)}")
print("PULLED_ROOTS=" + ",".join(sorted(root for root in roots if root in closure)))
for fqcn in sorted(roots):
    if fqcn in sources:
        print(f"ROOT {fqcn}")
