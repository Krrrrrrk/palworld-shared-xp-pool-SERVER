"""Build the two server distributions using only Python's standard library."""
import argparse
import json
import re
from pathlib import Path
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

ROOT = Path(__file__).resolve().parents[1]
SERVER = ROOT / "server"
SHARED = ROOT / "mod" / "SharedXPPool" / "Scripts"
PACKAGE = "SharedXPPoolServer"


def write_zip(path, files):
    # Stable timestamps and order so the exact reviewed bytes can be retained.
    with ZipFile(path, "w") as archive:
        for name, data in sorted(files.items()):
            entry = ZipInfo(name)
            entry.create_system = 3
            entry.external_attr = 0o100644 << 16
            archive.writestr(entry, data, compress_type=ZIP_DEFLATED)
    print(path)


def build(out, version=None):
    info = json.loads((SERVER / "Info.json").read_text(encoding="utf-8"))
    if version is None:
        version = info["Version"]
    if not re.fullmatch(r"[0-9]+\.[0-9]+\.[0-9]+(?:-[A-Za-z0-9.-]+)?", version):
        raise ValueError("Expected a version such as 1.0.0")
    info["Version"] = version
    if (info["PackageName"] != PACKAGE or info["Dependencies"] != ["UE4SSExperimentalPW"]
            or info["InstallRule"] != [{"Type": "Lua", "IsServer": True, "Targets": ["./Scripts"]}]):
        raise ValueError("Check the dedicated package, dependency and Lua server rule")

    # Never ship the upstream keyboard entry point, debug probe or save editor.
    files = {"Scripts/" + name: (folder / name).read_bytes()
             for folder, names in [(SERVER, ("main.lua", "config.lua")),
                                   (SHARED, ("later.lua", "players.lua", "pool.lua"))]
             for name in names}
    files["Scripts/LICENSE.txt"] = (ROOT / "LICENSE").read_bytes()
    out.mkdir(parents=True, exist_ok=True)
    workshop = out / f"{PACKAGE}-{version}-Workshop.zip"
    host = out / f"{PACKAGE}-{version}-HostForge.zip"
    write_zip(workshop, {
        **files,
        "Info.json": (json.dumps(info, indent=2) + "\n").encode(),
        "thumbnail.png": (ROOT / "mod" / "thumbnail-512.png").read_bytes(),
    })
    # Single UE4SS layout for HostForge's reviewed, non-Workshop ZIP channel.
    prefix = f"Mods/NativeMods/UE4SS/Mods/{PACKAGE}/"
    write_zip(host, {prefix + name: data for name, data in {**files, "enabled.txt": b""}.items()})
    return workshop, host


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("version", nargs="?", help="default from server/Info.json")
    parser.add_argument("--out", default=ROOT / "dist", type=Path)
    args = parser.parse_args()
    build(args.out, args.version)
