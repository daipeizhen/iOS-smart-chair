# Start macOS app with project API config
# - Cleans leftover flutter/dart processes
# - Launches the app on the macOS desktop target
# - Passes API_BASE_URL as a compile-time define

param(
  [string]$ApiBaseUrl = "https://sandbar-badass-subfloor.ngrok-free.dev/api",
  [string]$Device = "macos"
)

Write-Host "Cleaning leftover flutter/dart processes..."
Get-Process -Name dart -ErrorAction SilentlyContinue | ForEach-Object { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }
Get-Process -Name dartvm -ErrorAction SilentlyContinue | ForEach-Object { Stop-Process -Id $_.Id -Force -ErrorAction SilentlyContinue }

$flutterArgs = @("run","-d",$Device)
if ($ApiBaseUrl -ne "") {
  $flutterArgs += "--dart-define=API_BASE_URL=$ApiBaseUrl"
}

Write-Host "Starting flutter run on macOS device: $Device"
flutter @flutterArgs

Write-Host "Done. macOS launch complete."