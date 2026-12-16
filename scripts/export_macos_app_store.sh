#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
ARCHIVE_PATH="${ARCHIVE_PATH:-$ROOT_DIR/build/DdayMacAppStore.xcarchive}"
EXPORT_PATH="${EXPORT_PATH:-$ROOT_DIR/build/MacAppStoreExport}"
EXPORT_OPTIONS_PLIST="${EXPORT_OPTIONS_PLIST:-$ROOT_DIR/Apps/MacAppStore/ExportOptions-AppStoreConnect.plist}"
ALLOW_PROVISIONING_UPDATES="${ALLOW_PROVISIONING_UPDATES:-0}"

[[ -d "$ARCHIVE_PATH" ]] || { echo "Archive not found: $ARCHIVE_PATH" >&2; exit 1; }
[[ -f "$EXPORT_OPTIONS_PLIST" ]] || { echo "Export options not found: $EXPORT_OPTIONS_PLIST" >&2; exit 1; }
XCODEBUILD_ARGS=(
  -exportArchive
  -archivePath "$ARCHIVE_PATH"
  -exportPath "$EXPORT_PATH"
  -exportOptionsPlist "$EXPORT_OPTIONS_PLIST"
)
if [[ "$ALLOW_PROVISIONING_UPDATES" == "1" ]]; then
  XCODEBUILD_ARGS+=(-allowProvisioningUpdates)
fi
xcodebuild "${XCODEBUILD_ARGS[@]}"
echo "App Store export completed at $EXPORT_PATH"
