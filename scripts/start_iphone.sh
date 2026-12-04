#!/bin/zsh
set -e

# 可用環境變數覆寫模擬器名稱與後端網址。
DEVICE_NAME="${DEVICE_NAME:-iPhone 17 Pro}"
API_BASE_URL="${API_BASE_URL:-https://sandbar-badass-subfloor.ngrok-free.dev}"

# 啟動模擬裝置、等候就緒並顯示 Simulator 視窗。
xcrun simctl bootstatus "$DEVICE_NAME" -b
open -a Simulator

# 在指定裝置上啟動 Flutter，並傳入後端網址。
echo "Starting app on $DEVICE_NAME"
echo "API_BASE_URL=$API_BASE_URL"
flutter run -d "$DEVICE_NAME" --dart-define=API_BASE_URL="$API_BASE_URL"
