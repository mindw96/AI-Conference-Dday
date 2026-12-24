#!/bin/bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "$0")/../../.." && pwd)"
CHECK_BUILD_DIR="$(mktemp -d "${TMPDIR:-/tmp}/dday-watch-checks.XXXXXX")"
trap 'rm -rf "$CHECK_BUILD_DIR"' EXIT
TARGET="$(uname -m)-apple-macosx14.0"

xcrun swiftc -swift-version 6 -target "$TARGET" \
  -module-cache-path "$CHECK_BUILD_DIR/module-cache" \
  -emit-library -emit-module -module-name DdayCore \
  -emit-module-path "$CHECK_BUILD_DIR/DdayCore.swiftmodule" \
  "$ROOT_DIR"/Sources/DdayCore/Models/*.swift \
  "$ROOT_DIR"/Sources/DdayCore/Services/*.swift \
  -o "$CHECK_BUILD_DIR/libDdayCore.dylib"

xcrun swiftc -swift-version 6 -target "$TARGET" -parse-as-library \
  -module-cache-path "$CHECK_BUILD_DIR/module-cache" \
  -I "$CHECK_BUILD_DIR" -L "$CHECK_BUILD_DIR" -lDdayCore \
  -Xlinker -rpath -Xlinker "$CHECK_BUILD_DIR" \
  "$ROOT_DIR/Apps/Mobile/Shared/MobileWidgetSnapshotStore.swift" \
  "$ROOT_DIR/Apps/Mobile/Shared/WatchDeadlineState.swift" \
  "$ROOT_DIR/Apps/Mobile/Checks/WatchChecks.swift" \
  -o "$CHECK_BUILD_DIR/WatchChecks"

"$CHECK_BUILD_DIR/WatchChecks"
