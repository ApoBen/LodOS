# SPDX-License-Identifier: GPL-3.0-or-later
# Copyright (C) 2026 LodOS contributors
"""Per-game settings schema, defaults, validation, and env/launch-args mapping.

Option names and values come from vendored GameNative container configuration
(ContainerData, FEXCorePreset, Box86_64Preset, DXVKHelper, InputControlsManager)
and LodOS GameProfile (T315). Unsupported options are omitted.
"""

from __future__ import annotations

from dataclasses import asdict, dataclass
from typing import Any

RESOLUTIONS: list[str] = [
    "640x480",
    "800x600",
    "854x480",
    "960x540",
    "1024x768",
    "1280x720",
    "1280x800",
    "1280x960",
    "1366x768",
    "1600x900",
    "1920x1080",
    "2560x1440",
]

FPS_CAPS: list[int] = [0, 30, 60, 120]

UPSCALE_MODES: list[str] = ["blit", "fsr"]

GRAPHICS_DRIVERS: list[str] = ["Wrapper-gamenative"]

VULKAN_DRIVERS: list[tuple[str, str]] = [  # Adreno only; GameVulkanDriver.kt
    ("auto", "Otomatik (Qualcomm, DX12: Turnip)"),
    ("turnip", "Turnip"),
    ("qualcomm", "Qualcomm"),
]

DXVK_VERSIONS: list[str] = [
    "auto",  # Android picks by device (GameScreenSettings.kt)
    "none",
    "async-1.10.3",
    "1.11.1-sarek",
    "2.4.1-gplasync",
    "2.6.1-gplasync",
]

VKD3D_VERSIONS: list[str] = ["none", "2.14.1"]

VRAM_SIZES: list[str] = ["0", "512", "1024", "2048", "4096", "8192"]

GPU_NAMES: list[str] = [
    "Device",
    "NVIDIA GeForce GTX 480",
    "NVIDIA GeForce GTX 1060",
    "NVIDIA GeForce GTX 1080 Ti",
    "NVIDIA GeForce RTX 2060",
    "NVIDIA GeForce RTX 3070",
    "AMD Radeon RX 5700 / 5700 XT",
]

WINE_VERSIONS: list[str] = ["proton-11.0-2-arm64ec-13"]

EMULATORS: list[str] = ["FEXCore", "Box64"]

FEXCORE_PRESETS: list[str] = [
    "AUTO",  # Android picks: STABILITY for Unity Mono games (T679), else INTERMEDIATE
    "STABILITY",
    "COMPATIBILITY",
    "INTERMEDIATE",
    "PERFORMANCE",
    "EXTREME",
    "DENUVO",
]

BOX64_PRESETS: list[str] = [
    "STABILITY",
    "COMPATIBILITY",
    "INTERMEDIATE",
    "PERFORMANCE",
    "UNITY",
    "UNITY_MONO_BLEEDING_EDGE",
    "DENUVO",
]

CPU_CORE_PRESETS: list[tuple[str, str]] = [
    ("", "Tümü (Tüm Çekirdekler)"),
    ("4,5,6,7", "Performans (4-7)"),
    ("2,3,4,5,6,7", "6 Çekirdek (2-7)"),
    ("0,1,2,3", "Verimlilik (0-3)"),
    ("6,7", "Prime (6-7)"),
]

CONTROLS_PROFILES: list[tuple[int, str]] = [
    (0, "Physical Controller Default"),
    (1, "RTS"),
    (2, "Template (12 buttons)"),
    (3, "Virtual Gamepad"),
    (4, "FPS"),
    (5, "Hybrid Gamepad"),
]

_CPU_LIST_VALUES = {v for v, _ in CPU_CORE_PRESETS}
_CONTROLS_PROFILE_IDS = {pid for pid, _ in CONTROLS_PROFILES}


@dataclass
class GameCenterProfile:
    resolution: str = "1280x720"
    mangohud: bool = True
    fpsCap: int = 60
    upscaleMode: str = "blit"
    graphicsDriver: str = "Wrapper-gamenative"
    dxvkVersion: str = "auto"
    vulkanDriver: str = "auto"
    vkd3dVersion: str = "none"
    videoMemorySize: str = "0"
    gpuName: str = "Device"
    wineVersion: str = "proton-11.0-2-arm64ec-13"
    emulator: str = "FEXCore"
    fexcorePreset: str = "AUTO"
    box64Preset: str = "PERFORMANCE"
    cpuList: str = ""
    showControls: bool = True
    controlsProfileId: int = 0

    def to_dict(self) -> dict[str, Any]:
        return asdict(self)

    @classmethod
    def from_dict(cls, raw: dict[str, Any] | None) -> "GameCenterProfile":
        if not raw:
            return cls()
        p = cls()
        for key, val in raw.items():
            if hasattr(p, key):
                p = apply_setting(p, key, val)
        return p


def _parse_bool(value: Any) -> bool:
    if isinstance(value, bool):
        return value
    s = str(value).strip().lower()
    if s in {"1", "true", "on", "yes", "evet"}:
        return True
    if s in {"0", "false", "off", "no", "hayir", "hayır"}:
        return False
    raise ValueError(f"invalid boolean value: {value!r}")


def apply_setting(profile: GameCenterProfile, key: str, value: Any) -> GameCenterProfile:
    """Return a validated copy of [profile] with [key] updated."""
    data = profile.to_dict()
    if key == "resolution":
        s = str(value).strip()
        if s not in RESOLUTIONS:
            raise ValueError(f"unsupported resolution: {s}")
        data[key] = s
    elif key == "mangohud":
        data[key] = _parse_bool(value)
    elif key == "fpsCap":
        iv = int(value)
        if iv not in FPS_CAPS:
            raise ValueError(f"unsupported fpsCap: {iv}")
        data[key] = iv
    elif key == "upscaleMode":
        s = str(value).strip().lower()
        if s not in UPSCALE_MODES:
            raise ValueError(f"unsupported upscaleMode: {s}")
        data[key] = s
    elif key == "graphicsDriver":
        s = str(value).strip()
        if s not in GRAPHICS_DRIVERS:
            raise ValueError(f"unsupported graphicsDriver: {s}")
        data[key] = s
    elif key == "dxvkVersion":
        s = str(value).strip()
        if s not in DXVK_VERSIONS:
            raise ValueError(f"unsupported dxvkVersion: {s}")
        data[key] = s
    elif key == "vulkanDriver":
        s = str(value).strip().lower()
        if s not in {v for v, _ in VULKAN_DRIVERS}:
            raise ValueError(f"unsupported vulkanDriver: {s}")
        data[key] = s
    elif key == "vkd3dVersion":
        s = str(value).strip()
        if s not in VKD3D_VERSIONS:
            raise ValueError(f"unsupported vkd3dVersion: {s}")
        data[key] = s
    elif key == "videoMemorySize":
        s = str(value).strip()
        if s not in VRAM_SIZES:
            raise ValueError(f"unsupported videoMemorySize: {s}")
        data[key] = s
    elif key == "gpuName":
        s = str(value).strip()
        if s not in GPU_NAMES:
            raise ValueError(f"unsupported gpuName: {s}")
        data[key] = s
    elif key == "wineVersion":
        s = str(value).strip()
        if s not in WINE_VERSIONS:
            raise ValueError(f"unsupported wineVersion: {s}")
        data[key] = s
    elif key == "emulator":
        s = str(value).strip()
        if s not in EMULATORS:
            raise ValueError(f"unsupported emulator: {s}")
        data[key] = s
    elif key == "fexcorePreset":
        s = str(value).strip().upper()
        if s not in FEXCORE_PRESETS:
            raise ValueError(f"unsupported fexcorePreset: {s}")
        data[key] = s
    elif key == "box64Preset":
        s = str(value).strip().upper()
        if s not in BOX64_PRESETS:
            raise ValueError(f"unsupported box64Preset: {s}")
        data[key] = s
    elif key == "cpuList":
        s = str(value).strip()
        if s == "all":
            s = ""
        if s not in _CPU_LIST_VALUES:
            raise ValueError(f"unsupported cpuList: {s}")
        data[key] = s
    elif key == "showControls":
        data[key] = _parse_bool(value)
    elif key == "controlsProfileId":
        iv = int(value)
        if iv not in _CONTROLS_PROFILE_IDS:
            raise ValueError(f"unsupported controlsProfileId: {iv}")
        data[key] = iv
    else:
        raise KeyError(f"unknown setting: {key}")
    return GameCenterProfile(**data)


def profile_to_launch_args(profile: GameCenterProfile) -> dict[str, Any]:
    """Map [profile] into the structured payload and env hints understood by GameActivity."""
    env: dict[str, str] = {}
    if profile.fpsCap > 0:
        env["DXVK_FRAME_RATE"] = str(profile.fpsCap)
        env["MANGOHUD_CONFIG"] = f"fps_limit={profile.fpsCap}"
    if profile.mangohud:
        env["MANGOHUD"] = "1"
    if profile.videoMemorySize != "0":
        env["WRAPPER_VMEM_MAX_SIZE"] = profile.videoMemorySize
    env["HODLL"] = "libwow64fex.dll" if profile.emulator == "FEXCore" else "wowbox64.dll"
    return {
        "profile": profile.to_dict(),
        "env": env,
    }


def summarize_profile(profile: GameCenterProfile) -> str:
    """Short single-line summary for game cards and headers."""
    parts = [profile.resolution, profile.emulator]
    if profile.dxvkVersion not in ("none", "auto"):
        parts.append(f"DXVK {profile.dxvkVersion}")
    if profile.vulkanDriver == "turnip":
        parts.append("Turnip")
    if profile.vkd3dVersion != "none":
        parts.append(f"VKD3D {profile.vkd3dVersion}")
    if profile.mangohud:
        parts.append("MangoHud")
    if profile.fpsCap > 0:
        parts.append(f"{profile.fpsCap} FPS")
    return " · ".join(parts)
