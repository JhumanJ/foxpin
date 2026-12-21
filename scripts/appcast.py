#!/usr/bin/env python3
"""Sign a stapled Foxpin.dmg and its single-release Sparkle feed, or verify both."""

import argparse
from pathlib import Path
import plistlib
import re
import subprocess
import xml.etree.ElementTree as ET

ROOT = Path(__file__).resolve().parents[1]
ACCOUNT = "net.nahum.foxpin"
RELEASES = "https://github.com/JhumanJ/foxpin/releases"
SPARKLE = "http://www.andymatuschak.org/xml-namespaces/sparkle"
ET.register_namespace("sparkle", SPARKLE)
S = f"{{{SPARKLE}}}"


def require(condition, message):
    if not condition:
        raise SystemExit(f"Foxpin appcast: {message}")


def metadata(mounted, previous):
    source = plistlib.loads((ROOT / "Resources/Info.plist").read_bytes())
    info = plistlib.loads(mounted.read_bytes())
    version = (ROOT / "VERSION").read_text().strip()
    require(info["CFBundleShortVersionString"] == version, "version mismatch")
    require(info["CFBundleIdentifier"] == ACCOUNT, "wrong application")
    require(info["SUFeedURL"] == f"{RELEASES}/latest/download/appcast.xml", "wrong feed")
    for key in ("FoxpinDistribution", "SURequireSignedFeed", "SURequireFeedBundleIdentifier",
                "SUVerifyUpdateBeforeExtraction", "SUEnableAutomaticChecks"):
        require(info.get(key) is True, f"missing {key}")
    for key in ("SUAllowsAutomaticUpdates", "SUAllowsPackageUpdates", "SUEnableSystemProfiling"):
        require(info.get(key) is False, f"{key} must be false")
    require(info.get("SUScheduledCheckInterval") == 86400, "expected daily checks")
    for key in ("CFBundleVersion", "CFBundleShortVersionString", "LSMinimumSystemVersion",
                "SUFeedURL", "SUPublicEDKey"):
        require(info[key] == source[key], f"{key} differs from source")
    require(re.fullmatch(r"[1-9][0-9]*", info["CFBundleVersion"]), "invalid build number")
    if previous:
        old = plistlib.loads(previous.read_bytes())
        old_version = old["CFBundleShortVersionString"]
        require(tuple(map(int, version.split("."))) > tuple(map(int, old_version.split("."))),
                f"version must exceed {old_version}")
        require(int(info["CFBundleVersion"]) > int(old["CFBundleVersion"]), "increment CFBundleVersion")
        if "SUPublicEDKey" in old:
            require(old["SUPublicEDKey"] == info["SUPublicEDKey"], "Sparkle signing key changed")
    return info


def feed(info, dmg, signature):
    version = info["CFBundleShortVersionString"]
    notes = (ROOT / "RELEASE_NOTES.md").read_text(encoding="utf-8").strip()
    require(notes, "empty release notes")
    rss = ET.Element("rss", version="2.0")
    channel = ET.SubElement(rss, "channel")
    ET.SubElement(channel, "title").text = "Foxpin"
    ET.SubElement(channel, S + "bundleIdentifier").text = ACCOUNT
    item = ET.SubElement(channel, "item")
    ET.SubElement(item, "title").text = f"Foxpin {version}"
    ET.SubElement(item, S + "version").text = info["CFBundleVersion"]
    ET.SubElement(item, S + "shortVersionString").text = version
    ET.SubElement(item, S + "minimumSystemVersion").text = info["LSMinimumSystemVersion"]
    ET.SubElement(item, S + "hardwareRequirements").text = "arm64"
    ET.SubElement(item, "description", {S + "format": "plain-text"}).text = notes
    ET.SubElement(item, "enclosure", {
        "url": f"{RELEASES}/download/v{version}/{dmg.name}",
        "type": "application/octet-stream",
        "length": str(dmg.stat().st_size),
        S + "edSignature": signature,
    })
    ET.indent(rss)
    return rss


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--verify", action="store_true", help="Require a pre-existing, signed appcast.")
    parser.add_argument("--previous", type=Path, help="Info.plist from the last published version.")
    parser.add_argument("plist", type=Path, help="Contents/Info.plist in the mounted disk image.")
    parser.add_argument("directory", type=Path, help="Directory holding the final Foxpin.dmg.")
    args = parser.parse_args()
    info = metadata(args.plist, args.previous)
    dmg = args.directory / "Foxpin.dmg"
    xml = args.directory / "appcast.xml"
    # SwiftPM derives the package identity from the name of the source directory.
    bins = list(ROOT.glob(".build/artifacts/*/Sparkle/bin"))
    require(len(bins) == 1, "resolve the pinned Sparkle binary first")
    key = subprocess.check_output([bins[0] / "generate_keys", "--account", ACCOUNT, "-p"], text=True).strip()
    require(key and key == info["SUPublicEDKey"], "Sparkle key in Keychain does not match the app")
    sign = [bins[0] / "sign_update", "--account", ACCOUNT]
    if not args.verify:
        require(not xml.exists(), "appcast.xml already exists")
        signature = subprocess.check_output([*sign, "-p", dmg], text=True).strip()
        ET.ElementTree(feed(info, dmg, signature)).write(xml, encoding="utf-8", xml_declaration=True)
        subprocess.run([*sign, xml], check=True)

    # Verify both signatures and the exact metadata, including the immutable tag URL,
    # even when publishing a previously prepared candidate.
    subprocess.run([*sign, "--verify", xml], check=True)
    rss = ET.parse(xml).getroot()
    signature = rss.find("channel/item/enclosure").attrib[S + "edSignature"]
    subprocess.run([*sign, "--verify", dmg, signature], check=True)
    require(ET.tostring(rss) == ET.tostring(feed(info, dmg, signature)), "unexpected feed content")
    print("Verified signed Sparkle feed and DMG.")


if __name__ == "__main__":
    main()
