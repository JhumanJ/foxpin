"""Write a Finder window without asking for permission to drive Finder."""
import os
import struct
import sys
from pathlib import Path

from ds_store import DSStore
from mac_alias import Alias, Bookmark
from mac_alias.bookmark import (
    Data, URL, kBookmarkCNIDPath, kBookmarkPath, kBookmarkVolumePath, kBookmarkVolumeProperties,
    kBookmarkVolumeURL, kCFURLVolumeIsDiskImage, kCFURLVolumeIsEjectable, kCFURLVolumeIsInternal,
    kCFURLVolumeIsReadOnly, kCFURLVolumeIsRemovable,
)

mode, directory = sys.argv[1:]
volume = Path(directory).resolve()
background = volume / ".background.tiff"
store = volume / ".DS_Store"
positions = {"Foxpin.app": (166, 169), "Applications": (498, 169)}
bounds = "{{220, 140}, {664, 400}}"
mount = "/Volumes/Foxpin"

if mode == "create":
    # Record the IDs of files on the actual HFS+ volume. Never publish the
    # temporary mount point (which can include the maintainer's home folder).
    alias = Alias.for_file(str(background))
    alias.volume.posix_path = mount
    alias.target.folder_name = "Foxpin"
    bookmark = Bookmark.for_file(str(background))
    bookmark[kBookmarkVolumePath] = mount
    bookmark[kBookmarkVolumeURL] = URL("file://" + mount + "/")
    # mac_alias defaults to an internal hard disk. Foundation can otherwise
    # fail to resolve this bookmark after conversion to a read-only DMG.
    flags, mask, reserved = struct.unpack("<QQQ", bookmark[kBookmarkVolumeProperties].bytes)
    flags &= ~kCFURLVolumeIsInternal
    flags |= kCFURLVolumeIsDiskImage | kCFURLVolumeIsEjectable | kCFURLVolumeIsRemovable | kCFURLVolumeIsReadOnly
    bookmark[kBookmarkVolumeProperties] = Data(struct.pack("<QQQ", flags, mask, reserved))
    with DSStore.open(str(store), "w+") as finder:
        root = finder["."]
        root["vSrn"] = ("long", 1)
        root["icvl"] = ("type", b"icnv")
        root["bwsp"] = {
            "WindowBounds": bounds, "ShowToolbar": False, "ShowStatusBar": False,
            "ShowPathbar": False, "ShowSidebar": False, "ShowTabView": False,
            "ContainerShowSidebar": False, "PreviewPaneVisibility": False,
        }
        root["icvp"] = {
            "viewOptionsVersion": 1, "arrangeBy": "none", "labelOnBottom": True,
            "showIconPreview": True, "showItemInfo": False, "iconSize": 128.0,
            "textSize": 14.0, "scrollPositionX": 0.0, "scrollPositionY": 0.0,
            "gridOffsetX": 0.0, "gridOffsetY": 0.0, "gridSpacing": 100.0,
            "backgroundColorRed": 1.0, "backgroundColorGreen": 0.95, "backgroundColorBlue": 0.9,
            "backgroundType": 2, "backgroundImageAlias": alias.to_bytes(),
        }
        root["pBBk"] = bookmark
        for name, point in positions.items():
            finder[name]["Iloc"] = point
elif mode == "verify":
    def check(condition, message):
        if not condition:
            raise SystemExit("Invalid Foxpin DMG: " + message)

    check(os.readlink(volume / "Applications") == "/Applications", "Applications link")
    check({f.name for f in volume.iterdir() if not f.name.startswith(".")} == set(positions), "unexpected items")
    check(b"/Users/" not in store.read_bytes(), "private mount path")
    with DSStore.open(str(store), "r") as finder:
        root = finder["."]
        check(root["icvl"][1] == b"icnv" and root["bwsp"]["WindowBounds"] == bounds, "window")
        view = root["icvp"]
        check(view["arrangeBy"] == "none" and view["iconSize"] == 128 and view["backgroundType"] == 2, "icons")
        # Finder silently drops the entire view if even a grid or color key is missing.
        check(all(key in view for key in ("gridOffsetX", "gridOffsetY", "gridSpacing", "backgroundColorRed",
                                          "backgroundColorGreen", "backgroundColorBlue")), "incomplete icon view")
        alias = Alias.from_bytes(view["backgroundImageAlias"])
        bookmark = root["pBBk"]
        inode = background.stat().st_ino
        check(alias.target.cnid == inode and bookmark[kBookmarkCNIDPath] == [inode], "background file ID")
        check(bookmark[kBookmarkPath] == [background.name] and bookmark[kBookmarkVolumePath] == mount, "background path")
        (volume.parent / "image.bookmark").write_bytes(bookmark.to_bytes())
        for name, point in positions.items():
            check(finder[name]["Iloc"] == point, name + " position")
    print("Finder layout verified · Foxpin.app → Applications")
else:
    raise SystemExit("Expected create or verify")
