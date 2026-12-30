"""Check paired Vietnamese atlas and all image-backed login background layers."""
import hashlib
import json
import pathlib
import plistlib
import re
import struct
import sys

root = pathlib.Path(__file__).resolve().parent / "Resources/GameContent"
localized = root / "localized"
if len(sys.argv) > 1:
    root = pathlib.Path(sys.argv[1])
for entry in json.loads((localized / "manifest.json").read_text("utf-8")):
    data = (localized / entry["path"]).read_bytes()
    assert len(data) == entry["bytes"]
    assert hashlib.sha256(data).hexdigest() == entry["sha256"]

atlas = plistlib.loads((localized / "UI/Login_other.plist").read_bytes())
texture = atlas["metadata"]["textureFileName"]
data = (localized / "UI" / (texture + ".png")).read_bytes()
assert data[:8] == b"\x89PNG\r\n\x1a\n"
width, height = struct.unpack(">II", data[16:24])
for name, info in atlas["frames"].items():
    x, y, w, h = map(int, re.findall(r"-?\d+", info["textureRect"]))
    assert 0 <= x < x + w <= width and 0 <= y < y + h <= height, name

original = plistlib.loads((root / "assets/UI/Login_other.plist").read_bytes())
assert set(original["frames"]) <= set(atlas["frames"]), "Vietnamese atlas missing original frame names"
references = 0
for index in [8, 7, 6, 5, 2, 4, 3, 0, 9, 1]:
    text = (root / f"assets/LoginBack/Move{index}.8089").read_text("latin-1")
    for path in re.findall(r"^\s*path=([^;\r\n]+)", text, re.MULTILINE):
        assert (root / "assets" / path.strip()).is_file(), path
        references += 1
assert references >= 15, "Login background layers missing"
print(f"Verified Vietnamese login atlas ({len(atlas['frames'])} frames) and {references} background image references")
