# dmgbuild settings for the FlyEQ disk image: app on the left, arrow, Applications on the right.
# Called by scripts/release.sh with -D app=<path to FlyEQ.app> -D background=<path to background.tiff>.
import os

app = defines["app"]  # noqa: F821 (provided by dmgbuild)
appname = os.path.basename(app)

format = "UDZO"
filesystem = "HFS+"
files = [app]
symlinks = {"Applications": "/Applications"}
hide_extensions = [appname]

background = defines["background"]  # noqa: F821
# 660 × 400 content plus the title bar, so the whole background shows and no scroll bar appears.
window_rect = ((200, 120), (660, 428))
default_view = "icon-view"
show_status_bar = False
show_tab_view = False
show_toolbar = False
show_pathbar = False
show_sidebar = False
icon_size = 128
text_size = 13
# Icon centres, matching the glow spots in background.png (see scripts/render-assets.swift).
icon_locations = {appname: (170, 190), "Applications": (490, 190)}
