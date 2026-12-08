#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
CONFIG="${1:-release}"
BUILD_DIR="$ROOT_DIR/build"
APP_BUNDLE="$BUILD_DIR/TidyBar.app"
CONTENTS_DIR="$APP_BUNDLE/Contents"
MACOS_DIR="$CONTENTS_DIR/MacOS"
RESOURCES_DIR="$CONTENTS_DIR/Resources"

cd "$ROOT_DIR"

echo "==> Building TidyBar ($CONFIG)..."
swift build -c "$CONFIG" --product TidyBar

BIN_PATH="$(swift build -c "$CONFIG" --show-bin-path)/TidyBar"
if [[ ! -f "$BIN_PATH" ]]; then
  echo "Error: compiled binary not found at $BIN_PATH" >&2
  exit 1
fi

echo "==> Packaging $APP_BUNDLE..."
rm -rf "$APP_BUNDLE"
mkdir -p "$MACOS_DIR" "$RESOURCES_DIR"

cp "$BIN_PATH" "$MACOS_DIR/TidyBar"
chmod +x "$MACOS_DIR/TidyBar"
cp "$ROOT_DIR/Resources/Info.plist" "$CONTENTS_DIR/Info.plist"

# 生成或复制应用图标（失败时中止打包，不产出缺少图标的坏包）
if [[ -f "$ROOT_DIR/Resources/AppIcon.icns" ]]; then
  cp "$ROOT_DIR/Resources/AppIcon.icns" "$RESOURCES_DIR/AppIcon.icns"
else
  "$ROOT_DIR/Scripts/generate-icon.sh" "$RESOURCES_DIR/AppIcon.icns"
fi

# 签名：开发证书分发时自动启用 Hardened Runtime 与时间戳；本地构建默认 ad-hoc 签名
SIGN_IDENTITY="${CODESIGN_IDENTITY:--}"
echo "==> Signing with identity: $SIGN_IDENTITY"
if [[ "$SIGN_IDENTITY" == "-" ]]; then
  codesign --force --sign - "$APP_BUNDLE"
else
  codesign --force --options runtime --timestamp --sign "$SIGN_IDENTITY" "$APP_BUNDLE"
fi

echo "==> Done: $APP_BUNDLE"
echo "    Run: open \"$APP_BUNDLE\""
echo "    Install: cp -R \"$APP_BUNDLE\" /Applications/"
