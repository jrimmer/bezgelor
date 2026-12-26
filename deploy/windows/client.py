"""Read the player's client, never patch its archives or launcher settings."""
import ctypes
import os
from pathlib import Path
import shutil
import struct
import subprocess
import sys


def check(folder):
    exe = folder / "WildStar64.exe"
    patch = folder.parent / "Patch"
    for prefix in ("ClientData", "ClientDataEN"):
        for ext in (".archive", ".index"):
            if not (patch / (prefix + ext)).is_file():
                raise ValueError("Missing game archive")
    if os.name != "nt":
        # Locate the fixed version record in the PE without running the client.
        # This checks compatibility only. The player's executable is not trusted.
        with exe.open("rb") as source:
            data = source.read(64 * 1024 * 1024)
        tag = "VS_VERSION_INFO\0".encode("utf-16le")
        offset = data.find(tag)
        fixed = (offset + len(tag) + 3) & ~3
        if (not data.startswith(b"MZ") or offset < 0 or fixed + 16 > len(data)
                or struct.unpack_from("<I", data, fixed)[0] != 0xFEEF04BD
                or struct.unpack_from("<H", data, fixed + 12)[0] != 16042):
            raise ValueError("Expected WildStar build 16042")
        return patch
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
    command = ("/auth 127.0.0.1 /authNc 127.0.0.1 /lang en /patcher 127.0.0.1 "
               "/SettingsKey WildStar /realmDataCenterId 9")
    if os.name == "nt":
        subprocess.Popen(command, executable=str(folder / "WildStar64.exe"), cwd=folder)
        return
    root = Path(__file__).resolve().parent
    starter = root.parent / "start.exe"
    exe = "Z:" + str(folder / "WildStar64.exe").replace("/", "\\")
    subprocess.run([sys.executable, "-I", root / "mkstart.py", starter, exe, command], check=True)
    env = os.environ.copy()
    runner = shutil.which("wine") or shutil.which("wine64")
    if not runner:
        runner = shutil.which("umu-run")
        if not runner:
            raise FileNotFoundError("Install Wine or umu-run")
        env.setdefault("GAMEID", "umu-default")
        env.setdefault("PROTONPATH", "GE-Proton")
    if "WILDSTAR_PREFIX" in env:
        env["WINEPREFIX"] = env["WILDSTAR_PREFIX"]
    subprocess.Popen([runner, starter], cwd=folder, env=env, start_new_session=True)
