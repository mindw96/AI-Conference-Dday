#!/usr/bin/env bash
# SwiftPM generates the constant values, but a manually assembled .app also needs
# the same metadata and phrase resources that Xcode embeds in the store targets.
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
RESOURCES="${1:?Pass the staged Dday.app path}/Contents/Resources"
ARCH="$(uname -m)"
VALUES="$(find "$ROOT/.build" -path "*/Release/Dday-p.build/Objects-normal/$ARCH/Dday-primary.swiftconstvalues" -print -quit)"
if [[ -z "$VALUES" ]]; then
    echo "Dday's SwiftPM shortcut metadata is missing. Build the release product with Xcode 27.3 first." >&2
    exit 66
fi

# The Swift module name and the executable product name can differ.
TYPE="$(plutil -extract 0.typeName raw -o - "$VALUES")"
MODULE="${TYPE%%.*}"
WORK="$(mktemp -d /private/tmp/dday-shortcuts.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
printf '%s\n' "$VALUES" > "$WORK/values"
printf '%s\n' "$ROOT"/Sources/DdayApp/App/*.swift > "$WORK/sources"
for name in AppShortcuts ConferenceIntents; do
    xcrun xcstringstool compile "$ROOT/Apps/Shared/$name.xcstrings" --output-directory "$RESOURCES"
done
xcrun appintentsmetadataprocessor \
    --output "$RESOURCES" --module-name "$MODULE" \
    --toolchain-dir "$(xcode-select -p)/Toolchains/XcodeDefault.xctoolchain" \
    --sdk-root "$(xcrun --sdk macosx --show-sdk-path)" \
    --xcode-version "$(xcodebuild -version | awk '/Build version/ {print $3}')" \
    --platform-family macOS --deployment-target 13.0 --target-triple "$ARCH-apple-macosx13.0" \
    --source-file-list "$WORK/sources" --swift-const-vals-list "$WORK/values" \
    --deployment-aware-processing --force
test -s "$RESOURCES/Metadata.appintents/extract.actionsdata"

INFO="$1/Contents/Info.plist"
xcrun appintentsnltrainingprocessor \
    --infoplist-path "$INFO" --temp-dir-path "$WORK/ssu" \
    --bundle-id "$(plutil -extract CFBundleIdentifier raw -o - "$INFO")" \
    --product-path "$RESOURCES" --extracted-metadata-path "$RESOURCES/Metadata.appintents" \
    --source-file "$INFO" --source-file "$ROOT/Apps/Shared/AppShortcuts.xcstrings" --archive-ssu-assets
test -s "$RESOURCES/Metadata.appintents/root.ssu.yaml"
