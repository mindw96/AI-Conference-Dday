#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
PROJECT_DIR="$ROOT_DIR/Apps/MacAppStore"
ARCHIVE_PATH="${ARCHIVE_PATH:-$ROOT_DIR/build/DdayMacAppStore.xcarchive}"
ALLOW_PROVISIONING_UPDATES="${ALLOW_PROVISIONING_UPDATES:-0}"

xcodegen generate --spec "$PROJECT_DIR/project.yml"
mkdir -p "$(dirname "$ARCHIVE_PATH")"
XCODEBUILD_ARGS=(
  archive
  -project "$PROJECT_DIR/DdayMacAppStore.xcodeproj"
  -scheme DdayMacAppStore
  -configuration Release
  -destination "generic/platform=macOS"
  -archivePath "$ARCHIVE_PATH"
)
if [[ "$ALLOW_PROVISIONING_UPDATES" == "1" ]]; then
  XCODEBUILD_ARGS+=(-allowProvisioningUpdates)
fi
if [[ -n "${DERIVED_DATA_PATH:-}" ]]; then
  XCODEBUILD_ARGS+=(-derivedDataPath "$DERIVED_DATA_PATH")
fi
if [[ -n "${DEVELOPMENT_TEAM:-}" ]]; then
  XCODEBUILD_ARGS+=(DEVELOPMENT_TEAM="$DEVELOPMENT_TEAM")
fi
if [[ -n "${CODE_SIGN_IDENTITY:-}" ]]; then
  XCODEBUILD_ARGS+=(CODE_SIGN_IDENTITY="$CODE_SIGN_IDENTITY")
fi
if [[ -n "${CODE_SIGNING_ALLOWED:-}" ]]; then
  XCODEBUILD_ARGS+=(CODE_SIGNING_ALLOWED="$CODE_SIGNING_ALLOWED")
fi
xcodebuild "${XCODEBUILD_ARGS[@]}"
echo "Archive created at $ARCHIVE_PATH"
