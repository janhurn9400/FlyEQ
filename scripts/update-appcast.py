#!/usr/bin/env python3
"""Writes appcast.xml, the Sparkle feed the Mac app checks for updates (SUFeedURL in FlyEQ/project.yml).

Usage (from the repo root, after the DMG is built; scripts/release.sh calls it):
    python3 scripts/update-appcast.py <sign_update> [release-notes.md]

<sign_update> is Sparkle's signing tool (in the Sparkle package the Mac build resolved). It signs the DMG with
FlyEQ's EdDSA key from the login keychain (account "flyeq"); the app only installs updates with a valid signature.
The feed lists only the current release and points at the DMG of the GitHub release v<version>, so publish that
release with the same file. Commit appcast.xml with the release: the app reads it from the main branch.

For a local test, FLYEQ_APPCAST_URL_BASE replaces the download folder and FLYEQ_APPCAST_OUT the output file.
"""
import html
import os
import pathlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
REPO = "janhurn9400/FlyEQ"

project = (ROOT / "FlyEQ" / "project.yml").read_text()
version = re.search(r'MARKETING_VERSION: "(.+?)"', project).group(1)
build = re.search(r'CURRENT_PROJECT_VERSION: "(.+?)"', project).group(1)
min_macos = re.search(r'macOS: "(.+?)"', project).group(1)

if len(sys.argv) < 2:
    sys.exit(__doc__)
sign_update = sys.argv[1]
dmg = ROOT / "build" / "release" / f"FlyEQ-{version}.dmg"
if not dmg.exists():
    sys.exit(f"{dmg} missing, run scripts/release.sh first")

# sign_update prints: sparkle:edSignature="…" length="…"
signed = subprocess.run([sign_update, "--account", "flyeq", str(dmg)], check=True, capture_output=True, text=True).stdout
signature = re.search(r'sparkle:edSignature="([^"]+)"', signed).group(1)
length = re.search(r'length="(\d+)"', signed).group(1)

base = os.environ.get("FLYEQ_APPCAST_URL_BASE", f"https://github.com/{REPO}/releases/download/v{version}")
url = f"{base}/{dmg.name}"


def inline(text: str) -> str:
    text = html.escape(text, quote=False)
    text = re.sub(r"\*\*(.+?)\*\*", r"<b>\1</b>", text)
    text = re.sub(r"`(.+?)`", r"<code>\1</code>", text)
    return re.sub(r"\[(.+?)\]\((https?://[^)]+)\)", r'<a href="\2">\1</a>', text)


def notes_html(markdown: str) -> str:
    """Just enough Markdown for release notes: headings, bullet lists, paragraphs, bold, code, links."""
    out, in_list = [], False
    for line in markdown.splitlines():
        stripped = line.strip()
        bullet = re.match(r"[-*] (.*)", stripped)
        if in_list and not bullet:
            out.append("</ul>")
            in_list = False
        if not stripped:
            continue
        if bullet:
            if not in_list:
                out.append("<ul>")
                in_list = True
            out.append(f"<li>{inline(bullet.group(1))}</li>")
        elif heading := re.match(r"(#{1,6}) (.*)", stripped):
            level = min(len(heading.group(1)) + 1, 4)
            out.append(f"<h{level}>{inline(heading.group(2))}</h{level}>")
        else:
            out.append(f"<p>{inline(stripped)}</p>")
    if in_list:
        out.append("</ul>")
    return "\n".join(out)


notes = pathlib.Path(sys.argv[2]).read_text() if len(sys.argv) > 2 else f"FlyEQ {version}"

feed = f"""<?xml version="1.0" encoding="utf-8"?>
<rss version="2.0" xmlns:sparkle="http://www.andymatuschak.org/xml-namespaces/sparkle">
  <channel>
    <title>FlyEQ</title>
    <link>https://github.com/{REPO}</link>
    <item>
      <title>FlyEQ {version}</title>
      <sparkle:version>{build}</sparkle:version>
      <sparkle:shortVersionString>{version}</sparkle:shortVersionString>
      <sparkle:minimumSystemVersion>{min_macos}</sparkle:minimumSystemVersion>
      <link>https://github.com/{REPO}/releases/tag/v{version}</link>
      <description><![CDATA[
{notes_html(notes)}
      ]]></description>
      <enclosure url="{url}" length="{length}" type="application/x-apple-diskimage" sparkle:edSignature="{signature}"/>
    </item>
  </channel>
</rss>
"""
out = pathlib.Path(os.environ.get("FLYEQ_APPCAST_OUT", ROOT / "appcast.xml"))
out.write_text(feed)
print(f"{out.name}: FlyEQ {version} ({build}), {length} bytes")
