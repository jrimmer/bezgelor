"""Read the player's client, never patch its archives or launcher settings."""
import ctypes
import subprocess
import sys


def check(folder):
    exe = folder / "WildStar64.exe"
    patch = folder.parent / "Patch"
    for prefix in ("ClientData", "ClientDataEN"):
        for ext in (".archive", ".index"):
            if not (patch / (prefix + ext)).is_file():
                raise ValueError("Missing game archive")
    version = ctypes.WinDLL("version")
    size = version.GetFileVersionInfoSizeW(str(exe), None)
    data = ctypes.create_string_buffer(size)
    info = ctypes.POINTER(ctypes.c_uint32)()
    length = ctypes.c_uint()
    if not (size and version.GetFileVersionInfoW(str(exe), 0, size, data)
            and version.VerQueryValueW(data, "\\", ctypes.byref(info), ctypes.byref(length))
            and length.value >= 16 and info[0] == 0xFEEF04BD and info[3] & 65535 == 16042):
        raise ValueError("Expected WildStar build 16042")
    return patch


def extract(folder, world):
    subprocess.run([sys.executable, "-I", "tools/extract/extract_all.py",
                    "--client-dir", str(folder.parent / "Patch"), "--out", str(world / "data"),
                    "--terrain", "--terrain-out", str(world / "terrain")], check=True)
    if not (world / "data/manifest.json").is_file() or not any((world / "terrain").glob("*.bzt")):
        raise ValueError("Incomplete extraction")


def play(folder):
    check(folder)
    # WildStar requires /auth as the first token, without an argv[0].
    subprocess.Popen("/auth 127.0.0.1 /authNc 127.0.0.1 /lang en /patcher 127.0.0.1 "
                     "/SettingsKey WildStar /realmDataCenterId 9",
                     executable=str(folder / "WildStar64.exe"), cwd=folder)
