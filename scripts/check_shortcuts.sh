#!/usr/bin/env bash
set -euo pipefail
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
WORK="$(mktemp -d /private/tmp/dday-shortcut-checks.XXXXXX)"
trap 'rm -rf "$WORK"' EXIT
cd "$ROOT"
ARGS=(-swift-version 6 -target "$(uname -m)-apple-macosx13.0" -module-cache-path "$WORK/ModuleCache")
xcrun swiftc "${ARGS[@]}" -emit-library -emit-module -module-name DdayCore \
    -emit-module-path "$WORK/DdayCore.swiftmodule" -o "$WORK/libDdayCore.dylib" \
    Sources/DdayCore/Models/{Conference,ConferenceDeadline,DeadlineSelection}.swift \
    Sources/DdayCore/Services/{ConferenceStore,DeadlineCalculator,ConferenceShortcutCatalog}.swift
xcrun swiftc "${ARGS[@]}" -I "$WORK" -L "$WORK" -lDdayCore -Xlinker -rpath -Xlinker "$WORK" \
    Checks/DdayShortcutChecks/main.swift -o "$WORK/check"
"$WORK/check"
