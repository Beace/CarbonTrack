#!/usr/bin/env bash
set -euo pipefail

# CarbonTrack Desktop (Tauri v2) 一键构建并安装到本机 /Applications/CarbonTrack.app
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

echo "==> [1/4] 检查前端依赖与构建 Web 遥测舱..."
cd "${DESKTOP_DIR}"
if [[ ! -d "node_modules" ]]; then
  npm install --no-audit --no-fund
fi
npm run build

echo "==> [2/4] 编译 Tauri v2 原生 macOS Release 应用包..."
npx tauri build --bundles app

BUILT_APP="${DESKTOP_DIR}/src-tauri/target/release/bundle/macos/CarbonTrack.app"
if [[ ! -d "${BUILT_APP}" ]]; then
  echo "❌ 未找到编译产物: ${BUILT_APP}"
  exit 1
fi

echo "==> [3/4] 正在安装到 ${APP_DEST} 并执行本机签名..."
pkill -x "carbontrack-desktop" 2>/dev/null || true
pkill -x "CarbonTrack" 2>/dev/null || true
sleep 0.3

rm -rf "${APP_DEST}"
cp -R "${BUILT_APP}" "${APP_DEST}"
xattr -cr "${APP_DEST}" 2>/dev/null || true
codesign --force --deep --sign - "${APP_DEST}"

echo "==> [4/4] 正在启动 CarbonTrack 桌面端..."
open -a "${APP_DEST}"
echo "🎉 CarbonTrack 桌面端已成功安装到 ${APP_DEST} 并启动！"
