#!/usr/bin/env bash
set -euo pipefail

ROOT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")/.." && pwd)"
cd "$ROOT_DIR"

echo "==> Running TidyBarTestRunner..."
swift run TidyBarTestRunner

# 若环境安装了完整 Xcode，则同时执行 Swift Testing 用例
if xcodebuild -version >/dev/null 2>&1; then
  echo "==> Xcode detected; running swift test..."
  swift test
else
  echo "==> Note: Full Xcode not installed; skipped swift test (TidyBarTestRunner passed)."
fi
