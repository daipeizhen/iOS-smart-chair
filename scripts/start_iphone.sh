#!/bin/zsh
set -e

DEVICE_NAME="${DEVICE_NAME:-iPhone 17 Pro}"
API_BASE_URL="${API_BASE_URL:-https://sandbar-badass-subfloor.ngrok-free.dev}"

if ! flutter devices | grep -q "$DEVICE_NAME"; then
  echo "Simulator '$DEVICE_NAME' not detected yet. Booting..."
  xcrun simctl boot "$DEVICE_NAME" 2>/dev/null || true
fi

echo "Starting app on $DEVICE_NAME"
echo "API_BASE_URL=$API_BASE_URL"
flutter run -d "$DEVICE_NAME" --dart-define=API_BASE_URL="$API_BASE_URL"
