#!/usr/bin/env bash
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
FINAL_APP_DIR="${DDAY_APP_DIR:-$ROOT/build/Dday.app}"
STAGING_ROOT="$(mktemp -d /private/tmp/dday-build.XXXXXX)"
APP_DIR="$STAGING_ROOT/Dday.app"
SIGN_IDENTITY="${MACOS_SIGN_IDENTITY:-${SIGN_IDENTITY:-}}"
APP_VERSION="${APP_VERSION:-}"
APP_BUILD_VERSION="${APP_BUILD_VERSION:-}"

cleanup() {
  rm -rf "$STAGING_ROOT"
}
trap cleanup EXIT

version_to_build_number() {
  local version="${1%%-*}"
  local major minor patch rest
  IFS='.' read -r major minor patch rest <<< "$version"
  major="${major:-0}"
  minor="${minor:-0}"
  patch="${patch:-0}"

  if [[ "$major" =~ ^[0-9]+$ && "$minor" =~ ^[0-9]+$ && "$patch" =~ ^[0-9]+$ ]]; then
    printf "%d" $((10#$major * 10000 + 10#$minor * 100 + 10#$patch))
  else
    printf "%s" "$1"
  fi
}

clear_macos_metadata() {
  local target="$1"

  xattr -cr "$target" || true
  while IFS= read -r item; do
    xattr -d com.apple.FinderInfo "$item" 2>/dev/null || true
    xattr -d "com.apple.fileprovider.fpfs#P" "$item" 2>/dev/null || true
  done < <(find "$target" -print)
}

if [[ -z "$APP_BUILD_VERSION" && -n "$APP_VERSION" ]]; then
  APP_BUILD_VERSION="$(version_to_build_number "$APP_VERSION")"
fi

cd "$ROOT"
MACOS_SDK="$(xcrun --sdk macosx --show-sdk-path)"
# Also give Clang's linker driver -isysroot: Swift 6.4's --sysroot alone can
# record the deployment target as the SDK version in LC_BUILD_VERSION.
xcrun --sdk macosx swift build --sdk "$MACOS_SDK" -c release --product Dday \
  -Xswiftc -Xclang-linker -Xswiftc -isysroot \
  -Xswiftc -Xclang-linker -Xswiftc "$MACOS_SDK"
BUILD_DIR="$(xcrun --sdk macosx swift build --sdk "$MACOS_SDK" -c release --show-bin-path)"

rm -rf "$APP_DIR"
mkdir -p "$APP_DIR/Contents/MacOS"
mkdir -p "$APP_DIR/Contents/Resources"
mkdir -p "$APP_DIR/Contents/Frameworks"
cp "$BUILD_DIR/Dday" "$APP_DIR/Contents/MacOS/Dday"
cp "$ROOT/Support/Info.plist" "$APP_DIR/Contents/Info.plist"
if [[ -n "$APP_VERSION" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleShortVersionString $APP_VERSION" "$APP_DIR/Contents/Info.plist"
fi
if [[ -n "$APP_BUILD_VERSION" ]]; then
  /usr/libexec/PlistBuddy -c "Set :CFBundleVersion $APP_BUILD_VERSION" "$APP_DIR/Contents/Info.plist"
fi
cp "$ROOT/Support/AppIcon.icns" "$APP_DIR/Contents/Resources/AppIcon.icns"
cp "$ROOT/Sources/DdayApp/Resources/conferences.json" "$APP_DIR/Contents/Resources/conferences.json"
bash "$ROOT/scripts/build_shortcuts.sh" "$APP_DIR"

# Build the same WidgetKit extension as the store variant, under this app's bundle identifier.
EXTENSION="$APP_DIR/Contents/PlugIns/DdayLiveActivity.appex"
mkdir -p "$APP_DIR/Contents/PlugIns"
version="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP_DIR/Contents/Info.plist")"
build="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP_DIR/Contents/Info.plist")"
xcodebuild -project "$ROOT/Apps/MacAppStore/DdayMacAppStore.xcodeproj" \
  -scheme DdayLiveActivity -configuration Release -destination generic/platform=macOS \
  -derivedDataPath "$ROOT/.build/LiveActivity" CODE_SIGNING_ALLOWED=NO \
  PRODUCT_BUNDLE_IDENTIFIER=dev.mindw.Dday.liveactivity \
  MARKETING_VERSION="$version" CURRENT_PROJECT_VERSION="$build" ARCHS="$(uname -m)" build
ditto "$ROOT/.build/LiveActivity/Build/Products/Release/DdayLiveActivity.appex" "$EXTENSION"
SPARKLE_FRAMEWORK="$(find "$ROOT/.build/artifacts" -path "*/Sparkle.framework" -type d -print -quit 2>/dev/null || true)"
if [[ -z "$SPARKLE_FRAMEWORK" ]]; then
  echo "Missing Sparkle.framework. Run swift package resolve and build again." >&2
  exit 66
fi
ditto "$SPARKLE_FRAMEWORK" "$APP_DIR/Contents/Frameworks/Sparkle.framework"
chmod +x "$APP_DIR/Contents/MacOS/Dday"
clear_macos_metadata "$APP_DIR"

EXTENSION_ENTITLEMENTS="$ROOT/Apps/MacAppStore/Support/DdayLiveActivity.entitlements"
if [[ -n "$SIGN_IDENTITY" ]]; then
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" --entitlements "$EXTENSION_ENTITLEMENTS" "$EXTENSION"
  codesign --force --deep --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP_DIR/Contents/Frameworks/Sparkle.framework"
  clear_macos_metadata "$APP_DIR"
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP_DIR"
else
  codesign --force --sign - --entitlements "$EXTENSION_ENTITLEMENTS" "$EXTENSION"
  codesign --force --deep --sign - "$APP_DIR/Contents/Frameworks/Sparkle.framework"
  clear_macos_metadata "$APP_DIR"
  codesign --force --sign - "$APP_DIR"
fi

rm -rf "$FINAL_APP_DIR"
mkdir -p "$(dirname "$FINAL_APP_DIR")"
ditto --norsrc "$APP_DIR" "$FINAL_APP_DIR"

echo "Built $FINAL_APP_DIR"
