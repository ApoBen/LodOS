#!/usr/bin/env python3
# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Parse privacy-filtered adb device info dumps into a compatibility verdict or DEVICES.md row.

Rule sources in repository:
- android/app/build.gradle.kts: minSdk = 29 (Android 10+), abiFilters = arm64-v8a only.
- android/app/src/main/java/org/lodos/app/device/DeviceClass.kt:
    MALI -> panvk, ADRENO -> turnip, OTHER -> none (Xclipse, PowerVR, unknown).
- android/app/src/main/java/org/lodos/app/lite/LiteMode.kt:
    LOW_RAM_MB = 6144, MID_RAM_MB = 8192; weak GPUs Mali-G5x/G6x and Adreno 5xx/60x/61x.
- docs/DEVICES.md & docs/research/panvk-kbase.md & docs/research/panvk-dxvk-gap.md:
    Mali-G720 (5th-gen CSF) on /dev/mali0 tested on POCO X7 Pro -> partial, driver=panvk-kbase.
    Other Valhall/5th-gen CSF (G610/G710/G615/G715/G620/G925) -> likely, driver=panvk-kbase.
    Mali Bifrost (G31/G51/G52/G57/G72/G76) & pre-CSF Valhall (G68/G77/G78) -> unsupported for panvk-kbase.
- docs/DEVICES.md & docs/research/turnip-tablet.md & docs/research/turnip-android.md:
    Adreno 740 on /dev/kgsl-3d0 tested on Galaxy Tab S9 Ultra -> partial, driver=turnip.
    Other Adreno 6xx/7xx/8xx with /dev/kgsl-3d0 -> likely, driver=turnip.
    Adreno <= 5xx -> unsupported for modern Turnip KGSL.
"""

from __future__ import annotations

import argparse
from dataclasses import dataclass
from pathlib import Path
import re
import sys

PROP_BRACKET_RE = re.compile(r"^\[([^\]]+)\]:\s*\[(.*)\]\s*$")
PROP_EQ_RE = re.compile(r"^([A-Za-z0-9_.-]+)=(.*)$")
SECTION_RE = re.compile(r"^===\s*([A-Za-z0-9_.-]+)\s*===\s*$")


@dataclass
class DeviceReport:
    model: str
    soc: str
    gpu_name: str
    gpu_family: str
    android_version: str
    sdk: int | None
    ram_mb: int | None
    lite_tier: str
    arm64: bool
    gpu_node: str
    gpu_node_accessible: bool
    verdict: str
    driver: str
    reason: str


def parse_sections(text: str) -> dict[str, str]:
    sections: dict[str, list[str]] = {}
    current = "root"
    sections[current] = []
    for line in text.splitlines():
        m = SECTION_RE.match(line.strip())
        if m:
            current = m.group(1).lower()
            sections.setdefault(current, [])
        else:
            sections.setdefault(current, []).append(line)
    return {k: "\n".join(v) for k, v in sections.items()}


def parse_props(text: str) -> dict[str, str]:
    props: dict[str, str] = {}
    for raw in text.splitlines():
        line = raw.strip()
        m = PROP_BRACKET_RE.match(line)
        if m:
            if m.group(2):
                props[m.group(1)] = m.group(2)
            continue
        m = PROP_EQ_RE.match(line)
        if m and m.group(1).startswith(("ro.", "persist.", "dalvik.")):
            if m.group(2):
                props[m.group(1)] = m.group(2)
    return props


def parse_ram_mb(meminfo_text: str) -> int | None:
    m = re.search(r"MemTotal:\s*(\d+)\s*kB", meminfo_text, re.I)
    if not m:
        return None
    return int(m.group(1)) // 1024


def detect_gpu_nodes(node_text: str) -> tuple[bool, bool, str]:
    """Return (kgsl_accessible, mali_accessible, summary_node)."""
    kgsl_ok = False
    mali_ok = False
    for raw in node_text.splitlines():
        line = raw.strip()
        if not line or "no such file" in line.lower() or "permission denied" in line.lower():
            continue
        if "/dev/kgsl-3d0" in line and line.startswith("c"):
            if "rw" in line.split()[0]:
                kgsl_ok = True
        if "/dev/mali0" in line and line.startswith("c"):
            if "rw" in line.split()[0]:
                mali_ok = True
    nodes = []
    if kgsl_ok:
        nodes.append("/dev/kgsl-3d0")
    if mali_ok:
        nodes.append("/dev/mali0")
    return kgsl_ok, mali_ok, ", ".join(nodes) if nodes else "none"


def extract_gpu_name(sections: dict[str, str], props: dict[str, str]) -> str:
    gpu_props = sections.get("gpu_props", "")
    vk_text = sections.get("vulkaninfo", "")
    m = re.search(r"GLES:\s*[^,\n]+,\s*([^,\n]+)", gpu_props)
    if m:
        return m.group(1).strip()
    m = re.search(r'deviceName\s*[=:]\s*"?([^"\n]+)"?', vk_text)
    if m:
        return m.group(1).strip()
    for key in ("ro.hardware.vulkan", "ro.hardware.egl", "ro.soc.model", "ro.board.platform"):
        val = props.get(key, "")
        if val and any(k in val.lower() for k in ("adreno", "mali", "immortalis", "xclipse", "powervr", "img", "rogue")):
            return val
    hw = re.search(r"Hardware\s*:\s*(.+)", sections.get("cpuinfo", ""))
    if hw:
        return hw.group(1).strip()
    return "unknown"


def classify_gpu(gpu_name: str, soc_hint: str) -> tuple[str, str]:
    """Classify into (gpu_family, subtype_tag) using DEVICES.md & DeviceClass.kt rules."""
    text = f"{gpu_name} {soc_hint}".lower()

    m_adreno = re.search(r"adreno(?:\s*\(tm\))?\s*(\d{3})\b", text)
    if m_adreno:
        num = int(m_adreno.group(1))
        if num >= 800:
            return "Adreno 8xx", f"adreno-{num}"
        if num >= 700:
            return "Adreno 7xx", f"adreno-{num}"
        if num >= 600:
            return "Adreno 6xx", f"adreno-{num}"
        return "Adreno 5xx/older", f"adreno-{num}"
    if "adreno" in text or re.search(r"\b(qcom|sm8\d{3}|kalama)\b", text):
        return "Adreno 6xx/7xx/8xx", "adreno-unknown"

    if "xclipse" in text or re.search(r"\bs5e99\d{2}\b", text):
        return "Xclipse", "xclipse"

    if any(k in text for k in ("powervr", "rogue", "img ", "ge8", "gm9", "bxm", "dxt")):
        return "PowerVR", "powervr"

    m_imm = re.search(r"immortalis-?g(\d{3})", text)
    m_mali = re.search(r"mali-?g(\d{2,3})", text)
    if m_imm or m_mali:
        model = int((m_imm or m_mali).group(1))
        if model in (620, 720, 725, 925):
            return "Mali 5th-gen", f"mali-g{model}"
        if model in (610, 710, 615, 715):
            return "Mali Valhall", f"mali-g{model}-csf"
        if model in (68, 77, 78):
            return "Mali Valhall (pre-CSF)", f"mali-g{model}-precsf"
        return "Mali Bifrost", f"mali-g{model}-bifrost"
    if "mali" in text or re.search(r"\b(mt6\d{3}|mt8\d{3}|dimensity)\b", text):
        return "Mali Valhall/5th-gen", "mali-unknown"

    return "unknown", "unknown"


def compute_lite_tier(ram_mb: int | None, gpu_name: str, cpu_cores: int) -> str:
    """Mirror android/app/src/main/java/org/lodos/app/lite/LiteMode.kt."""
    weak = bool(
        re.search(r"mali-?g[56]\d\b", gpu_name, re.I)
        or re.search(r"adreno\D*(?:5\d\d|6[01]\d)\b", gpu_name, re.I)
    )
    if (ram_mb is not None and ram_mb <= 6144) or (cpu_cores and cpu_cores <= 4) or weak:
        return "LOW"
    if ram_mb is not None and ram_mb <= 8192:
        return "MID"
    return "HIGH"


def evaluate_report(text: str) -> DeviceReport:
    sections = parse_sections(text)
    props = parse_props(sections.get("sdk_and_abi", "") + "\n" + sections.get("getprop", "") + "\n" + sections.get("root", ""))

    manu = props.get("ro.product.manufacturer", "").strip()
    model_raw = props.get("ro.product.model", props.get("ro.product.vendor.model", "")).strip()
    device_code = props.get("ro.product.device", "").strip()
    if manu and model_raw and not model_raw.lower().startswith(manu.lower()):
        model = f"{manu} {model_raw}"
    else:
        model = model_raw or manu or device_code or "Unknown device"
    if device_code and device_code not in model:
        model = f"{model} ({device_code})"

    soc = (
        props.get("ro.soc.model")
        or props.get("ro.board.platform")
        or props.get("ro.hardware")
        or "unknown"
    ).strip()

    android_version = props.get("ro.build.version.release", "unknown").strip()
    sdk_str = props.get("ro.build.version.sdk", "")
    sdk = int(sdk_str) if sdk_str.isdigit() else None

    abilist = f"{props.get('ro.product.cpu.abi', '')} {props.get('ro.product.cpu.abilist', '')} {sections.get('uname', '')}"
    arm64 = ("arm64-v8a" in abilist.lower()) or ("aarch64" in abilist.lower())

    ram_mb = parse_ram_mb(sections.get("meminfo", ""))
    cpu_cores = len(re.findall(r"^processor\s*:", sections.get("cpuinfo", ""), re.M))

    gpu_name = extract_gpu_name(sections, props)
    gpu_family, gpu_tag = classify_gpu(gpu_name, f"{soc} {props.get('ro.hardware', '')}")
    lite_tier = compute_lite_tier(ram_mb, gpu_name, cpu_cores)

    kgsl_ok, mali_ok, gpu_node = detect_gpu_nodes(sections.get("gpu_nodes", ""))
    gpu_node_accessible = kgsl_ok or mali_ok

    if not arm64:
        verdict, driver = "unsupported", "none"
        reason = "CPU ABI is not arm64-v8a (required by android/app/build.gradle.kts)"
    elif sdk is not None and sdk < 29:
        verdict, driver = "unsupported", "none"
        reason = f"Android SDK {sdk} < 29 (Android 10+ required by android/app/build.gradle.kts)"
    elif gpu_family == "Xclipse":
        verdict, driver = "unsupported", "none"
        reason = "Samsung Xclipse RDNA maps to Gpu.OTHER in DeviceClass.kt; no Android kernel-node driver integrated"
    elif gpu_family == "PowerVR":
        verdict, driver = "unsupported", "none"
        reason = "PowerVR maps to Gpu.OTHER in DeviceClass.kt; no open-source Android Vulkan driver"
    elif gpu_family == "unknown":
        verdict, driver = "unsupported", "none"
        reason = "Unknown GPU family maps to Gpu.OTHER in DeviceClass.kt"
    elif gpu_family.startswith("Adreno"):
        if gpu_family == "Adreno 5xx/older":
            verdict, driver = "unsupported", "none"
            reason = "Adreno <=5xx lacks modern Turnip KGSL target support (DEVICES.md)"
        elif gpu_tag == "adreno-740" and kgsl_ok:
            verdict, driver = "partial", "turnip"
            reason = "Adreno 740 + /dev/kgsl-3d0 tested on Tab S9 Ultra (turnip-tablet.md); zero-copy & games pending"
        elif kgsl_ok:
            verdict, driver = "likely", "turnip"
            reason = f"{gpu_family} + accessible /dev/kgsl-3d0 matches Turnip KGSL target (DEVICES.md); hardware untested"
        else:
            verdict, driver = "partial", "turnip"
            reason = f"{gpu_family} detected for Turnip, but /dev/kgsl-3d0 was inaccessible in probe"
    elif gpu_family == "Mali Bifrost":
        verdict, driver = "unsupported", "none"
        reason = "Mali Bifrost lacks CSF architecture required by panvk-kbase (DEVICES.md; weak tier in LiteMode.kt)"
    elif gpu_family == "Mali Valhall (pre-CSF)":
        verdict, driver = "unsupported", "none"
        reason = "Mali Valhall pre-CSF (G68/G77/G78) lacks CSF hardware needed by panvk-kbase (DEVICES.md)"
    else:
        if gpu_tag == "mali-g720" and mali_ok:
            verdict, driver = "partial", "panvk-kbase"
            reason = "Mali-G720 + /dev/mali0 tested on POCO X7 Pro (panvk-kbase.md); zero-copy & DXVK pending"
        elif mali_ok:
            verdict, driver = "likely", "panvk-kbase"
            reason = f"{gpu_family} + accessible /dev/mali0 matches PanVK-kbase CSF target (DEVICES.md); hardware untested"
        else:
            verdict, driver = "partial", "panvk-kbase"
            reason = f"{gpu_family} detected, but /dev/mali0 was inaccessible in probe (fallback vk-bridge possible)"

    return DeviceReport(
        model=model,
        soc=soc,
        gpu_name=gpu_name,
        gpu_family=gpu_family,
        android_version=android_version,
        sdk=sdk,
        ram_mb=ram_mb,
        lite_tier=lite_tier,
        arm64=arm64,
        gpu_node=gpu_node,
        gpu_node_accessible=gpu_node_accessible,
        verdict=verdict,
        driver=driver,
        reason=reason,
    )


def format_text(r: DeviceReport) -> str:
    sdk_label = f" (SDK {r.sdk})" if r.sdk is not None else ""
    ram_label = f"{r.ram_mb / 1024:.1f} GB ({r.ram_mb} MB, {r.lite_tier} tier)" if r.ram_mb is not None else "unknown"
    node_label = f"yes ({r.gpu_node})" if r.gpu_node_accessible else "no (none)"
    return "\n".join([
        f"Device model: {r.model}",
        f"SoC: {r.soc}",
        f"GPU family: {r.gpu_family} ({r.gpu_name})",
        f"Android version: {r.android_version}{sdk_label}",
        f"RAM: {ram_label}",
        f"arm64: {'yes' if r.arm64 else 'no'}",
        f"GPU node accessible: {node_label}",
        f"VERDICT {r.verdict} driver={r.driver} reason={r.reason}",
    ])


def format_markdown_row(r: DeviceReport) -> str:
    sdk_label = f" (API {r.sdk})" if r.sdk is not None else ""
    driver_path = {
        "turnip": f"Turnip (`{r.gpu_node if r.gpu_node_accessible else '/dev/kgsl-3d0'}`) + Zink",
        "panvk-kbase": f"PanVK-kbase (`{r.gpu_node if r.gpu_node_accessible else '/dev/mali0'}`) + Zink",
        "none": "None (`gpuDriver = \"none\"`)",
    }[r.driver]
    ram_suffix = f", {round(r.ram_mb / 1024)} GB RAM" if r.ram_mb is not None else ""
    return (
        f"| **{r.model}** | {r.soc} | {r.gpu_name} ({r.gpu_family}) | "
        f"Android {r.android_version}{sdk_label}{ram_suffix} | {driver_path} | "
        f"**{r.verdict}** — {r.reason} | device-report fixture |"
    )


def main(argv: list[str] | None = None) -> int:
    parser = argparse.ArgumentParser(description="Analyze LodOS adb device-info dumps.")
    parser.add_argument("file", type=Path, help="Path to collected device-info dump")
    parser.add_argument("--markdown", action="store_true", help="Print a DEVICES.md Markdown table row")
    args = parser.parse_args(argv)

    text = args.file.read_text(encoding="utf-8", errors="replace")
    report = evaluate_report(text)
    if args.markdown:
        print(format_markdown_row(report))
    else:
        print(format_text(report))
    return 0


if __name__ == "__main__":
    sys.exit(main())
