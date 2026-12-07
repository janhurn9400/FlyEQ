#!/usr/bin/env python3
"""Adds a submitted preset to gallery/index.json (the FlyEQ preset gallery).

Usage: tools/gallery_add.py <preset.json | ->   (the ```json block of a "Gallery: …" issue, or a .flyeq file)
       tools/gallery_add.py --check            (validate the whole gallery)

Checks the same limits as the apps (shared/preset-format.md) so nothing invalid lands in the gallery; the apps
check again on their own. The id is made from the name, the date is today.
"""
import datetime
import json
import re
import sys
from pathlib import Path

INDEX = Path(__file__).resolve().parent.parent / "gallery/index.json"


def check_preset(p):
    assert p.get("format") == "flyeq-preset" and p.get("version") == 1, "not a FlyEQ preset (version 1)"
    name = p.get("name", "")
    assert isinstance(name, str) and 1 <= len(name.strip()) <= 40, "name: 1-40 characters"
    author = p.get("author")
    assert author is None or (isinstance(author, str) and len(author) <= 40), "author: up to 40 characters"
    assert p.get("base") is None or p["base"] in range(5), "base: 0-4 or null"
    mode = p.get("mode")
    if mode == "basic":
        t = p.get("tone")
        assert isinstance(t, list) and len(t) == 3 and all(isinstance(v, int) and -6 <= v <= 6 for v in t), "tone: 3 x -6..6"
    elif mode == "graphic":
        g = p.get("gains")
        assert isinstance(g, list) and len(g) == 10 and all(isinstance(v, int) and -12 <= v <= 12 for v in g), "gains: 10 x -12..12"
    elif mode == "parametric":
        b = p.get("bands")
        assert isinstance(b, list) and 1 <= len(b) <= 10, "bands: 1-10"
        for x in b:
            assert 20 <= x["frequency"] <= 20000 and -12 <= x["gain"] <= 12 and 0.1 <= x["q"] <= 10, f"band out of range: {x}"
    else:
        raise AssertionError(f"unknown mode {mode!r}")
    assert p.get("theme", 0) in range(10), "theme: 0-9"


def slug(name):
    s = re.sub(r"[^a-z0-9]+", "-", name.lower()).strip("-")
    return (s or "preset")[:50]


def main():
    index = json.loads(INDEX.read_text())
    assert index["format"] == "flyeq-gallery" and index["version"] == 1
    if sys.argv[1:] == ["--check"]:
        ids = [e["id"] for e in index["presets"]]
        assert len(ids) == len(set(ids)), "duplicate ids"
        for e in index["presets"]:
            check_preset(e["preset"])
        print(f"{len(ids)} presets, all valid")
        return
    text = sys.stdin.read() if sys.argv[1:] == ["-"] else Path(sys.argv[1]).read_text()
    preset = json.loads(text)
    check_preset(preset)
    ids = {e["id"] for e in index["presets"]}
    base = slug(preset["name"])
    pid, n = base, 2
    while pid in ids:
        pid, n = f"{base}-{n}", n + 1
    index["presets"].append({"id": pid, "added": datetime.date.today().isoformat(), "preset": preset})
    INDEX.write_text(json.dumps(index, indent=1, ensure_ascii=False) + "\n")
    print(f"added {pid}")


if __name__ == "__main__":
    main()
