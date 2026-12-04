# 在指定的 macOS 裝置上啟動應用程式，並傳入後端網址。

param(
  [string]$ApiBaseUrl = "https://sandbar-badass-subfloor.ngrok-free.dev/api",
  [string]$Device = "macos"
)

# 組合啟動參數，空的網址會使用應用程式預設值。
$flutterArgs = @("run","-d",$Device)
if ($ApiBaseUrl -ne "") {
  $flutterArgs += "--dart-define=API_BASE_URL=$ApiBaseUrl"
}

Write-Host "Starting flutter run on macOS device: $Device"
# 保留 Flutter 的失敗結束代碼，讓呼叫端能辨識錯誤。
flutter @flutterArgs
exit $LASTEXITCODE
