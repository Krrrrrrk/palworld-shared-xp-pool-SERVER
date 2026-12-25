"""Build, verify both layouts and exercise the packaged runtime in Lua 5.4."""
import json
import os
from pathlib import Path
import subprocess
import tempfile
from zipfile import ZipFile

from build_release import ROOT, build

with tempfile.TemporaryDirectory() as tmp:
    out = Path(tmp)
    workshop, host = build(out)
    with ZipFile(workshop) as w, ZipFile(host) as h:
        info = json.loads(w.read("Info.json"))
        prefix = "Mods/NativeMods/UE4SS/Mods/SharedXPPoolServer/"
        scripts = {"Scripts/" + file for file in
                   ("main.lua", "config.lua", "players.lua", "later.lua", "pool.lua", "LICENSE.txt")}
        assert set(w.namelist()) == scripts | {"Info.json", "thumbnail.png"}
        assert set(h.namelist()) == {prefix + name for name in scripts | {"enabled.txt"}}
        assert info["InstallRule"][0]["IsServer"] is True
        assert info["Dependencies"] == ["UE4SSExperimentalPW"]
        preview = w.read(info["Thumbnail"])
        assert preview == (ROOT / "server" / "thumbnail.png").read_bytes()
        assert preview.startswith(b"\x89PNG\r\n\x1a\n") and len(preview) < 1024 * 1024
        assert preview[16:24] == (512).to_bytes(4, "big") * 2
        assert w.read("Scripts/LICENSE.txt") == (ROOT / "LICENSE").read_bytes()
        assert all(w.read(name) == h.read(prefix + name) for name in scripts)
        w.extractall(out)
    subprocess.run([os.environ.get("LUA", "lua5.4"), "mod/tests/test_server.lua"],
                   env={**os.environ, "SERVER_SCRIPTS": (out / "Scripts").as_posix()},
                   cwd=ROOT, check=True)
