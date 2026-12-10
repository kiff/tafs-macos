#!/usr/bin/env python3
"""The system's permission prompts in the app's own languages: <lang>.lproj/InfoPlist.strings in the app's Resources for
every language CFBundleLocalizations declares. The microphone and speech lines are the iPhone's, from the pin's
ios/Tafs/InfoPlist.xcstrings, where the Mac's English is the same word for word; the camera line is the Mac's own
(App/camera-usage.json), since the Mac reads no code to pair. A language without one of the three lines stops the build.

    python3 scripts/infoplist-strings.py <Resources folder>
"""
import json
import os
import plistlib
import sys

FROM_IPHONE = ("NSMicrophoneUsageDescription", "NSSpeechRecognitionUsageDescription")
CAMERA = "NSCameraUsageDescription"


def quoted(text):
    return '"' + text.replace("\\", "\\\\").replace('"', '\\"').replace("\n", "\\n") + '"'


def lines():
    with open("App/Info.plist", "rb") as f:
        plist = plistlib.load(f)
    with open(".shared/ios/Tafs/InfoPlist.xcstrings", encoding="utf-8") as f:
        catalog = json.load(f)["strings"]
    with open("App/camera-usage.json", encoding="utf-8") as f:
        camera = json.load(f)
    out, missing = {}, []
    for lang in plist["CFBundleLocalizations"]:
        said = {}
        for key in FROM_IPHONE:
            value = ((catalog.get(key, {}).get("localizations", {}).get(lang) or {}).get("stringUnit") or {}).get("value")
            if lang == "en" and not value:
                value = plist.get(key)
            if value:
                said[key] = value
            else:
                missing.append(f"{lang} {key}")
        if camera.get(lang):
            said[CAMERA] = camera[lang]
        else:
            missing.append(f"{lang} {CAMERA}")
        out[lang] = said
    return out, missing


def main():
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    out, missing = lines()
    if missing:
        sys.exit("No permission line for: " + ", ".join(missing))
    for lang, said in out.items():
        folder = os.path.join(sys.argv[1], f"{lang}.lproj")
        os.makedirs(folder, exist_ok=True)
        with open(os.path.join(folder, "InfoPlist.strings"), "w", encoding="utf-8") as f:
            for key in sorted(said):
                f.write(f"{key} = {quoted(said[key])};\n")
    print(f"Permission prompts in {len(out)} languages")


if __name__ == "__main__":
    main()
