#!/usr/bin/env python3
"""Check Live Activities, shortcuts, and localization in a built Dday app."""
import argparse
import json
import plistlib
import subprocess
from pathlib import Path


def check(condition, message):
    if not condition:
        raise SystemExit(f"FAIL: {message}")


def strings(path):
    # The macOS 13 app uses OpenStep strings, while xcstrings compile to binary plists.
    return plistlib.loads(subprocess.check_output(["plutil", "-convert", "xml1", "-o", "-", str(path)]))


def validate(app):
    mac = (app / "Contents").is_dir()
    root = app / "Contents" if mac else app
    resources = root / "Resources" if mac else root
    info = plistlib.loads((root / "Info.plist").read_bytes())
    bundle = info["CFBundleIdentifier"]
    scheme = "dday-mac-live" if bundle == "dev.mindw.Dday" else "dday-live"
    check(info.get("NSSupportsLiveActivities") is True, "Live Activities must be enabled")
    check(any(scheme in item["CFBundleURLSchemes"] for item in info.get("CFBundleURLTypes", [])),
          "missing activity URL scheme")
    if mac:
        extension = root / "PlugIns/DdayLiveActivity.appex/Contents"
        metadata = plistlib.loads((extension / "Info.plist").read_bytes())
        check(metadata["CFBundleIdentifier"] == f"{bundle}.liveactivity", "wrong extension ID")
        check(metadata["NSExtension"]["NSExtensionPointIdentifier"] == "com.apple.widgetkit-extension",
              "invalid WidgetKit extension point")
        check(info["LSMinimumSystemVersion"] == "13.0", "the host must still support macOS 13")
        for key in ("CFBundleVersion", "CFBundleShortVersionString"):
            check(metadata[key] == info[key], f"{key} does not match")
        check((extension / "Resources/PrivacyInfo.xcprivacy").exists(), "missing privacy manifest")

    data = json.loads((resources / "Metadata.appintents/extract.actionsdata").read_bytes())
    actions = data["actions"]
    check(len(data["autoShortcuts"]) == 3, "expected three shortcuts")
    for name in ("LookupConferenceDeadlineIntent", "UpcomingConferenceDeadlinesIntent"):
        check("com.apple.link.systemProtocol.ToolIntent" in actions[name]["systemProtocols"], f"missing tool {name}")
        check(not actions[name]["openAppWhenRun"], f"{name} should not launch the UI")
    check(actions["OpenConferenceCalendarIntent"]["openAppWhenRun"], "calendar must open the app")
    shared = Path(__file__).resolve().parents[1] / "Apps/Shared/AppShortcuts.xcstrings"
    catalog = json.loads(shared.read_bytes())["strings"]
    for language in ("ko", "en"):
        folder = resources / f"{language}.lproj"
        phrases = strings(folder / "AppShortcuts.strings")
        intents = strings(folder / "ConferenceIntents.strings")
        for shortcut in data["autoShortcuts"]:
            check(shortcut["shortTitle"]["key"] in intents, "missing shortcut name")
            check(actions[shortcut["actionIdentifier"]]["title"]["key"] in intents, "missing action title")
            for template in shortcut["phraseTemplates"]:
                key = template["key"]
                expected = catalog[key]["localizations"][language]["stringUnit"]["value"]
                check(phrases.get(key) == expected, f"{language} translation out of sync for {key}")
    print(f"PASS: {bundle} Live Activities, routes, three shortcuts and Korean/English phrases")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path)
    validate(parser.parse_args().app)
