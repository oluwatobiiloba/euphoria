# The disk image's window, for dmgbuild. release.sh passes in the app and the folder with the background.
import os
app = defines["app"]
files = [app]
symlinks = {"Applications": "/Applications"}
icon = os.path.join(app, "Contents/Resources/AppIcon.icns")
background = os.path.join(defines["art"], "background.png")
format = "ULFO"
filesystem = "APFS"
window_rect = ((200, 160), (640, 400))
default_view = "icon-view"
icon_size = 128
text_size = 14
icon_locations = {"Euphoria.app": (170, 195), "Applications": (470, 195)}
