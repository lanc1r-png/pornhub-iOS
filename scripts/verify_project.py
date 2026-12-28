"""Offline project checks; does not replace Swift/Xcode compilation or iPhone tests."""
from collections import Counter
import hashlib
import json
from pathlib import Path
import plistlib
import re
import sys

ROOT = Path(__file__).resolve().parents[1]
APP = ROOT / "ICO-Visualizer"
PROJECT = ROOT / "ICO-Visualizer.xcodeproj/project.pbxproj"
project = PROJECT.read_text(encoding="utf-8")
errors = []


def require(condition, message):
    if not condition:
        errors.append(message)


def phase_names(section, kind):
    match = re.search(r"/\* Begin " + section + r" section \*/(.*?)/\* End " + section + r" section \*/", project, re.S)
    if not match:
        errors.append("Missing project section " + section)
        return []
    return re.findall(r"/\* (.*?) in " + kind + r" \*/", match.group(1))


sources = phase_names("PBXSourcesBuildPhase", "Sources")
files = [file.name for file in APP.rglob("*.swift")]
require(Counter(sources) == Counter(files), "Swift sources on disk and Xcode Sources phase differ")
require(len(files) == len(set(files)), "Duplicate Swift basenames need explicit path checking")
print(f"Checked {len(files)} Swift source references")

resources = phase_names("PBXResourcesBuildPhase", "Resources")
plist = plistlib.loads((APP / "Info.plist").read_bytes())
require(plist.get("CFBundleIdentifier") == "$(PRODUCT_BUNDLE_IDENTIFIER)", "Info.plist bundle identifier must use build settings")
for field, expected in (("CFBundleShortVersionString", "$(MARKETING_VERSION)"), ("CFBundleVersion", "$(CURRENT_PROJECT_VERSION)")):
    require(plist.get(field) == expected, "Unexpected " + field)
ids = re.findall(r'PRODUCT_BUNDLE_IDENTIFIER\s*=\s*([^;]+);', project)
require(len(ids) == 2 and all(value.strip('"') == "com.anonymous.ICO-visualizer" for value in ids), "Bundle identifier changed")
for field in ("MARKETING_VERSION", "CURRENT_PROJECT_VERSION"):
    values = re.findall(r'\b' + field + r'\s*=\s*([^;]+);', project)
    require(len(values) == 2 and len(set(values)) == 1, "Version inconsistent across configurations: " + field)
for resource in resources:
    require(any(APP.rglob(resource)), "Missing bundled resource " + resource)
for icon in plist.get("CFBundleIcons", {}).get("CFBundleAlternateIcons", {}).values():
    for basename in icon.get("CFBundleIconFiles", []):
        for suffix in (".png", "@2x.png", "@3x.png"):
            name = basename + suffix
            require((APP / "AppIconAlternate" / name).is_file() and name in resources, "Missing alternate icon " + name)
for contents in (APP / "Assets.xcassets").rglob("Contents.json"):
    data = json.loads(contents.read_text(encoding="utf-8"))
    for entry in data.get("images", []):
        if entry.get("filename"):
            require((contents.parent / entry["filename"]).is_file(), "Missing asset " + entry["filename"])
print(f"Checked {len(resources)} bundled resource references and asset manifests")

entry = re.compile(r'^"((?:[^"\\]|\\.)*)"\s*=\s*"((?:[^"\\]|\\.)*)"\s*;', re.M)
format_spec = re.compile(r'%(?:\d+\$)?(?:\d+)?(?:\.\d+)?(?:lld|ld|[@dfsu])')
locales = {}
for lang in ("en", "ru"):
    strings = (APP / f"{lang}.lproj/Localizable.strings").read_text(encoding="utf-8")
    rows = entry.findall(strings)
    require(bool(rows), "No localization entries for " + lang)
    require(len(rows) == len(dict(rows)), "Duplicate localization keys for " + lang)
    locales[lang] = dict(rows)
require(locales["en"].keys() <= locales["ru"].keys(), "Missing Russian localization keys")
for key, value in locales["en"].items():
    if key in locales["ru"]:
        require(format_spec.findall(value) == format_spec.findall(locales["ru"][key]), "Different format arguments for " + key)
print(f"Checked {len(locales['en'])} English and {len(locales['ru'])} Russian localization entries")

podfile = (ROOT / "Podfile").read_bytes()
lock = (ROOT / "Podfile.lock").read_text(encoding="utf-8")
require("PODFILE CHECKSUM: " + hashlib.sha1(podfile).hexdigest() in lock, "Podfile.lock checksum mismatch")
require(not any(name in lock or name in podfile.decode() for name in ("ImageViewer.swift", "CCBottomRefreshControl")), "Removed pods are still declared")
print("Checked CocoaPods lockfile")
if errors:
    for error in errors:
        print("ERROR:", error, file=sys.stderr)
    sys.exit(1)
print("Source checks passed (no Swift compilation performed).")
