#!/bin/zsh
set -e

# 可用環境變數覆寫模擬器名稱與後端網址。
DEVICE_NAME="${DEVICE_NAME:-iPhone 17 Pro}"

# 啟動模擬裝置、等候就緒並顯示 Simulator 視窗。
xcrun simctl bootstatus "$DEVICE_NAME" -b
open -a Simulator

# 未指定網址時沿用 ApiService，避免腳本保留舊主機。
args=(run -d "$DEVICE_NAME")
if [[ -n "${API_BASE_URL:-}" ]]; then
  args+=("--dart-define=API_BASE_URL=$API_BASE_URL")
fi
flutter "${args[@]}"
