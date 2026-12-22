# The disk image's window, for dmgbuild. release.sh passes in the app and the folder with the background.
import base64
import os
import subprocess

from mac_alias import Bookmark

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


# In macOS 26, Finder leaves the window white unless its pointer to the background is like the ones macOS makes, and
# dmgbuild's isn't. macOS also puts in where on this Mac the disk image was made and a token for it, so only what
# says where the background is on its own disk is kept: its path, numbers and dates, then the disk's.
KEPT = {0x1004, 0x1005, 0x1010, 0x1040, 0x2000, 0x2002, 0x2005, 0x2010, 0x2011, 0x2012, 0x2013, 0x2020}


def pointer(_, path):
    script = """ObjC.import("Foundation"); function run(paths) { return $.NSURL.fileURLWithPath(paths[0])
        .bookmarkDataWithOptionsIncludingResourceValuesForKeysRelativeToURLError(0, $(), $(), $())
        .base64EncodedStringWithOptions(0).js }"""
    made = subprocess.run(["osascript", "-l", "JavaScript", "-e", script, path], check=True, capture_output=True).stdout
    bookmark = Bookmark.from_bytes(base64.b64decode(made))
    number, record = bookmark.tocs[0]
    if record[0x1004] != ["Volumes", "Euphoria", os.path.basename(path)]:
        raise SystemExit("The disk image isn't at /Volumes/Euphoria. Eject the other one first.")
    return Bookmark([(number, {key: value for key, value in record.items() if key in KEPT})])


Bookmark.for_file = classmethod(pointer)
