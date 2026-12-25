#!/usr/bin/env bash
set -euo pipefail

# CarbonTrack 一键编译签名并安装/续期到真机脚本
# 适用场景：免费个人 Apple ID (7天描述文件续期) 或付费开发者账号真机更新
PROJECT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
if [[ -f "${PROJECT_DIR}/.env.local" ]]; then
  # shellcheck disable=SC1091
  source "${PROJECT_DIR}/.env.local"
fi

DERIVED_DATA="${PROJECT_DIR}/.build/iphoneos"
TEAM_ID="${DEVELOPMENT_TEAM:-}"
BUNDLE_ID="${CARBONTRACK_BUNDLE_ID:-com.beace.carbontrack}"

if [[ -z "${TEAM_ID}" ]]; then
  echo "❌ 未配置 DEVELOPMENT_TEAM（Apple 开发者 Team ID）。"
  echo "   请通过环境变量传入：DEVELOPMENT_TEAM=YOUR_TEAM_ID ./scripts/install_iphone.sh"
  echo "   或在项目根目录创建 .env.local（参考 .env.example）写入 DEVELOPMENT_TEAM=YOUR_TEAM_ID"
  exit 1
fi

echo "==> [1/3] 正在检测已连接的 iPhone..."
DEVICE_ID="${1:-}"
if [[ -z "${DEVICE_ID}" ]]; then
  DEVICE_ID="$(xcrun devicectl list devices | awk '/available \(paired\)|connected/ && /iPhone/ {for(i=1;i<=NF;i++) if ($i ~ /^[0-9A-F-]{36}$/) {print $i; exit}}')"
fi

if [[ -z "${DEVICE_ID}" ]]; then
  echo "❌ 未检测到已连接并配对的 iPhone，请用数据线或同一局域网连接手机并解锁屏幕后重试。"
  exit 1
fi
echo "✅ 目标设备 CoreDevice ID: ${DEVICE_ID}"

echo "==> [2/3] 正在使用 Team ${TEAM_ID} 编译并自动更新签名描述文件..."
xcodebuild \
  -project "${PROJECT_DIR}/CarbonTrack.xcodeproj" \
  -scheme CarbonTrack \
  -configuration Release \
  -destination "generic/platform=iOS" \
  -derivedDataPath "${DERIVED_DATA}" \
  DEVELOPMENT_TEAM="${TEAM_ID}" \
  CARBONTRACK_BUNDLE_ID="${BUNDLE_ID}" \
  CODE_SIGN_STYLE=Automatic \
  -allowProvisioningUpdates \
  build | tail -n 25

APP_PATH="${DERIVED_DATA}/Build/Products/Release-iphoneos/CarbonTrack.app"
if [[ ! -d "${APP_PATH}" ]]; then
  echo "❌ 未找到编译产物: ${APP_PATH}"
  exit 1
fi

echo "==> [3/3] 正在将 CarbonTrack 安装到你的 iPhone..."
xcrun devicectl device install app --device "${DEVICE_ID}" "${APP_PATH}"
echo "🎉 CarbonTrack 已成功安装并刷新签名有效期！"
