#!/usr/bin/env python3
"""Adds the current release to altstore/source.json, the app source for AltStore, SideStore and other signing apps.

Usage (from the repo root, after scripts/release.sh):
    python3 scripts/update-altstore-source.py [release-notes.md]

Reads the version from FlyEQ/project.yml and the IPA from build/release/. The entry points to the IPA in the
GitHub release v<version>, so publish that release with the same file. The source itself is served straight
from the repo (raw.githubusercontent.com); no website is needed.
"""
import datetime
import json
import pathlib
import re
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
REPO = "janhurn9400/FlyEQ"
SOURCE = ROOT / "altstore" / "source.json"
RAW = f"https://raw.githubusercontent.com/{REPO}/main"

project = (ROOT / "FlyEQ" / "project.yml").read_text()
version = re.search(r'MARKETING_VERSION: "(.+?)"', project).group(1)
build = re.search(r'CURRENT_PROJECT_VERSION: "(.+?)"', project).group(1)
bundle_id = re.search(r'PRODUCT_BUNDLE_IDENTIFIER: (\S+)\n', project).group(1)
ipa = ROOT / "build" / "release" / f"FlyEQ-{version}.ipa"
if not ipa.exists():
    sys.exit(f"{ipa} missing, run scripts/release.sh first")

notes = pathlib.Path(sys.argv[1]).read_text().strip() if len(sys.argv) > 1 else f"FlyEQ {version}"


def usage(key: str) -> str:
    return re.search(rf'INFOPLIST_KEY_{key}: "(.+?)"', project).group(1)


source = json.loads(SOURCE.read_text()) if SOURCE.exists() else {}
source.update({
    "name": "FlyEQ",
    "identifier": "io.github.flyeq.source",
    "subtitle": "Controller for Airoha earbuds",
    "description": "FlyEQ controls earbuds with an Airoha AB157x chip: battery, noise control and a real equalizer.",
    "iconURL": f"{RAW}/FlyEQ/Assets.xcassets/AppIcon.appiconset/ios-1024.png",
    "headerURL": f"{RAW}/docs/images/banner.png",
    "website": f"https://github.com/{REPO}",
    "tintColor": "#7B6CFF",
    "news": source.get("news", []),
})
apps = source.setdefault("apps", [{}])
app = apps[0]
if app.get("bundleIdentifier") not in (None, bundle_id):
    # A new bundle ID is a new app for the signing apps: older IPAs carry the old ID, so drop their entries.
    app["versions"] = []
app.update({
    "name": "FlyEQ",
    "bundleIdentifier": bundle_id,
    "developerName": "janhurn9400",
    "subtitle": "Battery, noise control and a real EQ for Airoha earbuds",
    "localizedDescription": (
        "FlyEQ controls earbuds with an Airoha AB157x chip. Battery for both buds and the case, noise control, "
        "the factory EQ presets and your own EQs (simple, 10 bands or fully parametric). Personal Tuning adapts "
        "the sound to your ears after a short hearing test, and Find my sound builds an EQ from A/B comparisons "
        "with your own music. Share EQs as a QR code, card or file, and switch them from the widgets or the "
        "Dynamic Island. Native on iOS 26 with Liquid Glass. Open source (GPL-3.0)."
    ),
    "iconURL": source["iconURL"],
    "tintColor": source["tintColor"],
    "category": "utilities",
    "screenshots": [f"{RAW}/docs/images/{name}.png" for name in ("ios-overview", "ios-editor-simple", "ios-personal-tuning", "ios-find-my-sound", "ios-eqs", "ios-share")],
    "appPermissions": {
        "entitlements": ["com.apple.security.application-groups"],
        "privacy": {key: usage(key) for key in (
            "NSBluetoothAlwaysUsageDescription", "NSCameraUsageDescription", "NSPhotoLibraryAddUsageDescription")},
    },
})
versions = [v for v in app.get("versions", []) if v.get("version") != version]
versions.insert(0, {
    "version": version,
    "buildVersion": build,
    "date": datetime.date.today().isoformat(),
    "localizedDescription": notes,
    "downloadURL": f"https://github.com/{REPO}/releases/download/v{version}/FlyEQ-{version}.ipa",
    "size": ipa.stat().st_size,
    "minOSVersion": re.search(r'iOS: "(.+?)"', project).group(1),
})
app["versions"] = versions

SOURCE.parent.mkdir(exist_ok=True)
SOURCE.write_text(json.dumps(source, ensure_ascii=False, indent=2) + "\n")
print(f"{SOURCE.relative_to(ROOT)}: FlyEQ {version} ({build}), {ipa.stat().st_size} bytes")
