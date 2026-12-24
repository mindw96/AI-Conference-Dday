#!/usr/bin/env python3
"""Validate release requirements in the built iOS app, not just project settings."""
import argparse
import plistlib
from pathlib import Path

from check_apple_features import validate as validate_apple_features


def require(condition, message):
    if not condition:
        raise SystemExit(f"FAIL: {message}")


def read_plist(path):
    require(path.is_file(), f"Missing {path}")
    with path.open("rb") as stream:
        return plistlib.load(stream)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("app", type=Path, help="Built DdayMobile.app")
    app = parser.parse_args().app
    info = read_plist(app / "Info.plist")
    require(any(key in info for key in (
        "UILaunchScreen", "UILaunchScreens", "UILaunchStoryboardName", "UILaunchStoryboards"
    )), "The iOS 27 SDK requires a launch screen")
    require(isinstance(info.get("UIApplicationSceneManifest"), dict),
            "The app must declare its scene-based life cycle")
    require(bool(info.get("NSCalendarsWriteOnlyAccessUsageDescription")),
            "Calendar writes require a usage description")

    validate_apple_features(app)

    extension = app / "PlugIns/DdayWidgets.appex"
    widget = read_plist(extension / "Info.plist")
    watch_app = app / "Watch/DdayWatch.app"
    watch = read_plist(watch_app / "Info.plist")
    watch_extension = watch_app / "PlugIns/DdayWatchWidgets.appex"
    watch_widget = read_plist(watch_extension / "Info.plist")
    phone_id = info.get("CFBundleIdentifier")
    require(bool(phone_id), "The iOS app must have a bundle identifier")
    require(watch.get("CFBundleIdentifier") == f"{phone_id}.watchkitapp",
            "The embedded Watch app must have the companion bundle identifier")
    require(watch_widget.get("CFBundleIdentifier") == f"{phone_id}.watchkitapp.widgets",
            "The Watch widget bundle identifier must extend its containing app's identifier")
    require(watch.get("WKCompanionAppBundleIdentifier") == phone_id,
            "The Watch app must declare its iPhone companion")
    require(watch.get("WKApplication") is True,
            "The Watch app must declare the modern single-target watchOS application format")
    require(watch.get("WKRunsIndependentlyOfCompanionApp", False) is False
            and watch.get("WKWatchOnly", False) is False,
            "The Watch app requires its iPhone companion to select a deadline")
    for bundle, metadata in ((watch_app, watch), (watch_extension, watch_widget)):
        require(metadata.get("MinimumOSVersion") == "10.0",
                f"{bundle.name} must preserve watchOS 10.0 compatibility")
        require(bool({"WatchOS", "WatchSimulator"}.intersection(metadata.get("CFBundleSupportedPlatforms", []))),
                f"{bundle.name} must be built for watchOS")
    primary_icon = watch.get("CFBundleIcons", {}).get("CFBundlePrimaryIcon", {})
    require(primary_icon.get("CFBundleIconName", watch.get("CFBundleIconName")) == "AppIcon"
            and (watch_app / "Assets.car").is_file(),
            "The Watch app must include its compiled AppIcon asset")

    bundles = ((app, info), (extension, widget), (watch_app, watch), (watch_extension, watch_widget))
    for bundle, metadata in bundles:
        for key in ("CFBundleVersion", "CFBundleShortVersionString"):
            require(info.get(key) and info[key] == metadata.get(key),
                    f"{bundle.name} and iOS app {key} must match")
    for bundle, metadata in ((extension, widget), (watch_extension, watch_widget)):
        require(metadata.get("NSExtension", {}).get("NSExtensionPointIdentifier") == "com.apple.widgetkit-extension",
                f"{bundle.name} must declare its WidgetKit extension metadata")
    for bundle, _ in bundles:
        privacy = read_plist(bundle / "PrivacyInfo.xcprivacy")
        defaults = next((entry for entry in privacy.get("NSPrivacyAccessedAPITypes", [])
                         if entry.get("NSPrivacyAccessedAPIType") == "NSPrivacyAccessedAPICategoryUserDefaults"), {})
        require({"CA92.1", "1C8F.1"}.issubset(defaults.get("NSPrivacyAccessedAPITypeReasons", [])),
                f"{bundle.name} must declare local and App Group defaults access")
        require(privacy.get("NSPrivacyTracking") is False,
                f"{bundle.name} must preserve Dday's no-tracking declaration")
    print(f"PASS: iOS launch, scenes, calendar; embedded Watch app, icons, compatibility; all widget versions and privacy; SDK={info.get('DTSDKName')}")


if __name__ == "__main__":
    main()
