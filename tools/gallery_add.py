#!/usr/bin/env python3
"""Adds a submitted preset to gallery/index.json (the FlyEQ preset gallery).

Usage: tools/gallery_add.py --issue <number>   (a "Gallery: …" issue; needs the gh CLI)
       tools/gallery_add.py --check            (validate the whole gallery)

The author is the GitHub account that opened the issue (so it can't be faked), the name and description come from the
issue's "**Name:**" and "**Description:**" lines, the preset from its ```json block. Checks the same limits as the apps
(shared/preset-format.md) so nothing invalid lands in the gallery; the apps check again on their own. The id is
made from the name, the date is today. Review the issue before adding it.
"""
import datetime
import json
import re
import subprocess
import sys
from pathlib import Path

INDEX = Path(__file__).resolve().parent.parent / "gallery/index.json"
CLONE_MODELS = {m["id"]: m for m in json.loads((INDEX.parent.parent / "shared/fixtures/clone-models.json").read_text())["models"]}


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
    # Origin (optional): where it was made; the apps' "My Earbuds" filter goes by model and tuning.
    device = p.get("device")
    assert device is None or (isinstance(device, str) and 1 <= len(device.strip()) <= 40), "device: 1-40 characters"
    model = p.get("model")
    assert model is None or (isinstance(model, str) and re.fullmatch(r"[a-z0-9.-]{1,40}", model)), "model: a-z 0-9 . -"
    if model is not None:
        # Must be in the community table: the apps only offer its models for the chip they read, so anything else was
        # edited by hand. (The preset's chip family says nothing here: it is AB157x for every chip FlyEQ shares from.)
        assert model in CLONE_MODELS, f"model {model!r} is not in shared/fixtures/clone-models.json"
    tuning = p.get("tuning")
    assert tuning is None or (isinstance(tuning, str) and re.fullmatch(r"[0-9a-f]{8}", tuning)), "tuning: 8 hex digits"


LOGIN = re.compile(r"^(?!-)(?!.*--)[A-Za-z0-9-]{1,39}(?<!-)$")


def clean_description(text):
    return " ".join("".join(" " if ord(c) < 32 or c in "\u2028\u2029" else c for c in text).split())[:140]


def check_entry(e):
    assert re.fullmatch(r"[a-z0-9-]{1,60}", e["id"]), f"bad id {e['id']!r}"
    assert re.fullmatch(r"\d{4}-\d{2}-\d{2}", e["added"]), f"bad date {e['added']!r}"
    assert LOGIN.match(e.get("github", "")), f"bad GitHub name {e.get('github')!r}"
    assert e.get("official", False) or clean_description(e.get("description", "")), "community presets need a description"
    check_preset(e["preset"])


def from_issue(number):
    raw = subprocess.run(["gh", "issue", "view", str(number), "--repo", "janhurn9400/FlyEQ", "--json", "author,body,title"],
                         check=True, capture_output=True, text=True).stdout
    issue = json.loads(raw)
    body = issue["body"]
    block = re.search(r"```json\s*\n(.*?)\n```", body, re.S)
    assert block, "no ```json block in the issue"
    desc = re.search(r"\*\*Description:\*\*\s*(.+)", body)
    assert desc, "no **Description:** line in the issue"
    preset = json.loads(block.group(1))
    # The "**Name:**" line wins over the JSON's name: submitters rename their EQ there (the app fills in its own name).
    name = re.search(r"\*\*Name:\*\*\s*(.+)", body)
    if name and clean_description(name.group(1)):
        preset["name"] = clean_description(name.group(1))[:40]
    return preset, issue["author"]["login"], clean_description(desc.group(1))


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
            check_entry(e)
        print(f"{len(ids)} presets, all valid")
        return
    if len(sys.argv) != 3 or sys.argv[1] != "--issue":
        sys.exit(__doc__)
    preset, login, description = from_issue(sys.argv[2])
    preset["author"] = login
    check_preset(preset)
    ids = {e["id"] for e in index["presets"]}
    base = slug(preset["name"])
    pid, n = base, 2
    while pid in ids:
        pid, n = f"{base}-{n}", n + 1
    entry = {"id": pid, "added": datetime.date.today().isoformat(), "github": login, "description": description,
             "preset": preset}
    check_entry(entry)
    index["presets"].append(entry)
    INDEX.write_text(json.dumps(index, indent=1, ensure_ascii=False) + "\n")
    print(f"added {pid} by @{login}: {description}")

if __name__ == "__main__":
    main()
