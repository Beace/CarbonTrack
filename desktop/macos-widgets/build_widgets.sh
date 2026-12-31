#!/usr/bin/env bash
set -euo pipefail

# Builds native macOS WidgetKit extension (`CarbonTrackWidgets.appex`) and
# in-process Swift reload bridge (`libcarbontrack_widget_bridge.dylib`),
# then embeds & signs them inside the target CarbonTrack.app bundle (inside-out signing).
#
# Usage:
#   ./build_widgets.sh /path/to/CarbonTrack.app [signing_identity]

APP_BUNDLE="${1:-}"
SIGN_IDENTITY="${2:--}"
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
BUILD_DIR="${SCRIPT_DIR}/.build"
SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
ARCH="$(uname -m)"
if [[ "${ARCH}" != "arm64" && "${ARCH}" != "x86_64" ]]; then
  ARCH="arm64"
fi
TARGET_TRIPLE="${ARCH}-apple-macosx14.0"

mkdir -p "${BUILD_DIR}"

echo "==> [WidgetKit] Compiling CarbonTrackWidgets.appex (${TARGET_TRIPLE})..."
APPEX_DIR="${BUILD_DIR}/CarbonTrackWidgets.appex"
rm -rf "${APPEX_DIR}"
mkdir -p "${APPEX_DIR}/Contents/MacOS" "${APPEX_DIR}/Contents/Resources"

xcrun swiftc \
  -O \
  -parse-as-library \
  -application-extension \
  -sdk "${SDK_PATH}" \
  -target "${TARGET_TRIPLE}" \
  -framework SwiftUI \
  -framework WidgetKit \
  -framework Foundation \
  -Xlinker -e -Xlinker _NSExtensionMain \
  -o "${APPEX_DIR}/Contents/MacOS/CarbonTrackWidgets" \
  "${SCRIPT_DIR}/Sources/WidgetModels.swift" \
  "${SCRIPT_DIR}/Sources/WidgetVisualComponents.swift" \
  "${SCRIPT_DIR}/Sources/ReadinessSmallWidget.swift" \
  "${SCRIPT_DIR}/Sources/TelemetryOverviewWidget.swift" \
  "${SCRIPT_DIR}/Sources/CarbonTrackWidgetsBundle.swift"

cp "${SCRIPT_DIR}/Info.plist" "${APPEX_DIR}/Contents/Info.plist"

echo "==> [WidgetKit] Compiling libcarbontrack_widget_bridge.dylib..."
BRIDGE_DYLIB="${BUILD_DIR}/libcarbontrack_widget_bridge.dylib"
xcrun swiftc \
  -O \
  -emit-library \
  -parse-as-library \
  -sdk "${SDK_PATH}" \
  -target "${TARGET_TRIPLE}" \
  -framework WidgetKit \
  -framework Foundation \
  -Xlinker -install_name -Xlinker "@rpath/libcarbontrack_widget_bridge.dylib" \
  -o "${BRIDGE_DYLIB}" \
  "${SCRIPT_DIR}/Bridge/WidgetReloadBridge.swift"

if [[ -n "${APP_BUNDLE}" ]]; then
  if [[ ! -d "${APP_BUNDLE}" ]]; then
    echo "❌ App bundle not found: ${APP_BUNDLE}"
    exit 1
  fi

  echo "==> [WidgetKit] Embedding into ${APP_BUNDLE}..."
  mkdir -p "${APP_BUNDLE}/Contents/PlugIns" "${APP_BUNDLE}/Contents/Frameworks"
  rm -rf "${APP_BUNDLE}/Contents/PlugIns/CarbonTrackWidgets.appex"
  cp -R "${APPEX_DIR}" "${APP_BUNDLE}/Contents/PlugIns/CarbonTrackWidgets.appex"
  cp "${BRIDGE_DYLIB}" "${APP_BUNDLE}/Contents/Frameworks/libcarbontrack_widget_bridge.dylib"

  echo "==> [WidgetKit] Inside-out signing (dylib -> appex -> host app)..."
  codesign --force --sign "${SIGN_IDENTITY}" \
    "${APP_BUNDLE}/Contents/Frameworks/libcarbontrack_widget_bridge.dylib"
  codesign --force --sign "${SIGN_IDENTITY}" \
    --entitlements "${SCRIPT_DIR}/CarbonTrackWidgets.entitlements" \
    "${APP_BUNDLE}/Contents/PlugIns/CarbonTrackWidgets.appex"
  codesign --force --sign "${SIGN_IDENTITY}" \
    "${APP_BUNDLE}"

  echo "✅ Embedded & signed CarbonTrackWidgets.appex inside ${APP_BUNDLE}"
else
  echo "✅ Built standalone artifacts in ${BUILD_DIR}"
fi
