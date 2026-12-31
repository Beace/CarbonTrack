#!/usr/bin/env bash
set -euo pipefail

# CarbonTrack Desktop (Tauri v2 + Native macOS WidgetKit) 一键构建并安装到 /Applications/CarbonTrack.app
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
DESKTOP_DIR="${PROJECT_DIR}/desktop"
APP_DEST="/Applications/CarbonTrack.app"

export PATH="$HOME/.cargo/bin:$PATH"
if [[ -d "$HOME/.nvm/versions/node" ]]; then
  LATEST_NVM_BIN="$(ls -d "$HOME/.nvm/versions/node"/*/bin 2>/dev/null | sort -V | tail -n 1 || true)"
  if [[ -n "${LATEST_NVM_BIN}" ]]; then
    export PATH="${LATEST_NVM_BIN}:$PATH"
  fi
fi

echo "==> [1/5] 检查前端依赖与构建 Web 遥测舱..."
cd "${DESKTOP_DIR}"
if [[ ! -d "node_modules" ]]; then
  npm install --no-audit --no-fund
fi
npm run build

echo "==> [2/5] 编译 Tauri v2 原生 macOS Release 应用包..."
npx tauri build --bundles app

BUILT_APP="${DESKTOP_DIR}/src-tauri/target/release/bundle/macos/CarbonTrack.app"
if [[ ! -d "${BUILT_APP}" ]]; then
  echo "❌ 未找到编译产物: ${BUILT_APP}"
  exit 1
fi

echo "==> [3/5] 正在安装到 ${APP_DEST}..."
pkill -x "carbontrack-desktop" 2>/dev/null || true
pkill -x "CarbonTrack" 2>/dev/null || true
sleep 0.3

rm -rf "${APP_DEST}"
cp -R "${BUILT_APP}" "${APP_DEST}"
xattr -cr "${APP_DEST}" 2>/dev/null || true

echo "==> [4/5] 编译并嵌入 macOS 原生 WidgetKit 小组件扩展与实时刷新桥接..."
# Auto-pick a stable local Apple Development / Developer ID cert so macOS TCC remembers
# Bluetooth permission across rebuilds (fallback to ad-hoc "-" when no local cert exists).
SIGN_IDENTITY="${CARBONTRACK_SIGN_IDENTITY:-}"
if [[ -z "${SIGN_IDENTITY}" ]]; then
  SIGN_IDENTITY="$(security find-identity -v -p codesigning 2>/dev/null \
    | sed -nE 's/.*"((Developer ID Application|Apple Development):[^"]+)".*/\1/p' \
    | head -n 1 || true)"
fi
if [[ -z "${SIGN_IDENTITY}" ]]; then
  SIGN_IDENTITY="-"
  echo "    ⚠️ 未检测到本机 Apple 签名证书，回退为 ad-hoc 签名（每次重编可能重新询问蓝牙权限）"
else
  echo "    🔐 使用稳定本机签名证书：${SIGN_IDENTITY}"
fi

"${DESKTOP_DIR}/macos-widgets/build_widgets.sh" "${APP_DEST}" "${SIGN_IDENTITY}"

# Register embedded app + WidgetKit extension with LaunchServices / PlugInKit
/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister -f "${APP_DEST}" 2>/dev/null || true
pluginkit -a "${APP_DEST}/Contents/PlugIns/CarbonTrackWidgets.appex" 2>/dev/null || true
pluginkit -e use -i com.beace.carbontrack.desktop.widgets 2>/dev/null || true

echo "==> [5/5] 正在启动 CarbonTrack 桌面端（菜单栏常驻 + 桌面小组件已就绪）..."
open -a "${APP_DEST}"
echo "🎉 CarbonTrack 桌面端与 macOS 原生小组件已成功安装到 ${APP_DEST}！"
echo "💡 提示：右键 Mac 桌面 → 「编辑小组件」搜索 CarbonTrack 即可添加到桌面或通知中心。"
