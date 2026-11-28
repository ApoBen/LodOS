#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""vk-gap (T206): report Vulkan extensions/features a translation layer needs vs a device.

Requirement files (data/vk-requirements/*.json) are extracted from upstream source
(see each file's "source" key). Device input is `vulkaninfo --json` output (old
"features10..13" / "VkPhysicalDeviceFeatures*" style, or nested "capabilities" style),
or a synthetic file {"synthetic_all":true,"extensions":[...],"features":[...]}.

usage: vk-gap.py <vulkaninfo.json|synthetic.json> [reqfile.json ...]
  prints: OK|MISSING ext|feat|api <name>, OPT-OK|OPT-ABSENT ext <name>,
          VERDICT <req-basename> init=yes|no missing=<n>   (per req file)
Exit 0 always (report only). Run with python3 -I.
"""
import json
import os
import re
import sys


def _ver(v):
    """'1.3.278' / 4206592 -> (major, minor) or None."""
    if isinstance(v, int):
        return ((v >> 22) & 0x7F, (v >> 12) & 0x3FF)
    m = re.match(r"^(\d+)\.(\d+)", str(v))
    return (int(m.group(1)), int(m.group(2))) if m else None


def _walk_ext(node, out):
    """Collect extension names from any 'extensions' list/dict in the tree."""
    if isinstance(node, dict):
        for k, v in node.items():
            if k.lower() == "extensions":
                if isinstance(v, list):
                    for e in v:
                        if isinstance(e, str):
                            out.add(e)
                        elif isinstance(e, dict) and "name" in e:
                            out.add(e["name"])
                elif isinstance(v, dict):
                    out.update(v.keys())
            else:
                _walk_ext(v, out)
    elif isinstance(node, list):
        for e in node:
            _walk_ext(e, out)


def _walk_feat(node, out, in_feat=False):
    """Collect feature name -> bool under any ancestor key containing 'feature'
    (VkPhysicalDeviceFeatures, ...Vulkan12Features, features10..13, capabilities.features)."""
    if isinstance(node, dict):
        for k, v in node.items():
            if k.lower() == "extensions":
                continue
            if isinstance(v, bool):
                if in_feat:
                    out[k] = out.get(k, False) or v
            else:
                _walk_feat(v, out, in_feat or ("feature" in k.lower()) or k.lower().startswith("features"))
    elif isinstance(node, list):
        for e in node:
            _walk_feat(e, out, in_feat)


def load_device(path):
    """Return (name, api_version|None, extensions set, features dict name->bool)."""
    with open(path, encoding="utf-8") as f:
        j = json.load(f)
    if j.get("synthetic_all") is True:
        # synthetic test input: everything listed is supported; no apiVersion given
        return ("synthetic", None, set(j.get("extensions", [])),
                {f: True for f in j.get("features", [])})
    dev = j
    for key in ("devices", "Devices", "physicalDevices"):
        if isinstance(j.get(key), list) and j[key]:
            dev = j[key][0]
            break
    exts, feats = set(), {}
    _walk_ext(dev, exts)
    _walk_feat(dev, feats)
    cap_dev = dev.get("capabilities", {}).get("device", {}) if isinstance(dev.get("capabilities"), dict) else {}
    cap_props = cap_dev.get("properties", {}) if isinstance(cap_dev.get("properties"), dict) else {}
    vk_props = (
        dev.get("VkPhysicalDeviceProperties")
        or cap_props.get("VkPhysicalDeviceProperties")
        or cap_props
    )
    if not isinstance(vk_props, dict):
        vk_props = {}
    name = dev.get("deviceName") or vk_props.get("deviceName", "?")
    api = dev.get("apiVersion")
    if api is None:
        api = vk_props.get("apiVersion")
    return (name, _ver(api) if api is not None else None, exts, feats)


def check(req_path, dev):
    name, api, exts, feats = dev
    base = os.path.basename(req_path)
    base = base[:-5] if base.endswith(".json") else base
    with open(req_path, encoding="utf-8") as f:
        req = json.load(f)
    missing = unknown = 0
    fext = req.get("feature_ext", {})
    if "api_version_min" in req:
        want = _ver(req["api_version_min"])
        if api is None:
            print(f"UNKNOWN api min={req['api_version_min']} (device apiVersion not in input)")
        elif api >= want:
            print(f"OK api >= {req['api_version_min']}")
        else:
            print(f"MISSING api < {req['api_version_min']} (device {api[0]}.{api[1]})")
            missing += 1
    for e in req.get("extensions_required", []):
        if e in exts:
            print(f"OK ext {e}")
        else:
            print(f"MISSING ext {e}")
            missing += 1
    for ft in req.get("features_required", []):
        gate = fext.get(ft)  # extension whose feature struct carries ft (None = core)
        if ft in feats and feats[ft]:
            print(f"OK feat {ft}")
        elif ft in feats:
            print(f"MISSING feat {ft}")
            missing += 1
        elif gate is not None and gate not in exts:
            print(f"MISSING feat {ft} (ext {gate} absent)")
            missing += 1
        else:
            # not in the dump: cannot confirm either way
            print(f"UNKNOWN feat {ft} (not in input)")
            unknown += 1
    for e in req.get("extensions_optional", []):
        print(f"OPT-OK ext {e}" if e in exts else f"OPT-ABSENT ext {e}")
    ok = missing == 0 and unknown == 0
    print(f"VERDICT {base} init={'yes' if ok else 'no'} missing={missing} unknown={unknown}")


def main(argv):
    if len(argv) < 2:
        print(__doc__)
        return 0
    try:
        dev = load_device(argv[1])
    except (OSError, ValueError) as e:
        print(f"ERROR reading {argv[1]}: {e}")
        return 0
    print(f"DEVICE {dev[0]} apiVersion={'%d.%d' % dev[1] if dev[1] else 'unknown'} "
          f"exts={len(dev[2])} feats={len(dev[3])}")
    for r in argv[2:]:
        try:
            check(r, dev)
        except (OSError, ValueError) as e:
            print(f"ERROR reading {r}: {e}")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
