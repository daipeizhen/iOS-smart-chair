# Smart Chair

以 Flutter / Dart 開發的智慧座椅應用程式，主要目標平台為 iOS。App 透過 REST API 取得帳號、座椅狀態、坐姿歷史與健康介入資料。

## 功能

- **健康總覽**：合併儀表板與報表，顯示目前坐姿、分數、風險、就座時間、座椅連線與電量，以及姿勢分布、平均分數與穩定度。
- **座椅管理**：登入後選擇線上座椅、入座、同步狀態與執行坐姿校準。
- **AI 姿勢建議**：依目前姿勢及選填的症狀描述取得建議，呈現推薦伸展與影片連結。
- **健康花園**：每日伸展任務、倒數練習、完成回饋、點數、等級、連續天數及完成紀錄。
- **通知**：檢視姿勢提醒及週報，支援篩選與重新同步。
- **帳號與設定**：登入、註冊、忘記密碼、個人資料、頭像上傳、座椅切換、密碼更新及帳號刪除。
- **平台介面**：iOS 採用 Cupertino 底部分頁列與頁面轉場；其他 Flutter 平台維持對應導覽。
- **主頁操作**：右上角齒輪開啟個人設定，旁邊的登出按鈕結束目前帳號工作階段。

## 技術

- Flutter；Dart SDK `^3.11.1`
- `http`、`shared_preferences`：REST API 與本機狀態保存
- `fl_chart`：坐姿分布圖表
- `file_picker`：選取頭像圖片
- `url_launcher`：開啟推薦影片

## 開發環境

- Flutter SDK（包含符合 `pubspec.yaml` 限制的 Dart SDK）
- iOS 開發需使用 macOS、Xcode 及 iOS Simulator；實機安裝需設定 Apple Development Team 與簽署設定
- 其他 Flutter 目標平台需安裝其對應 SDK/工具鏈

## 安裝與執行

在專案根目錄安裝依賴：

```sh
flutter pub get
```

在 macOS 啟動 iPhone Simulator 並執行 App：

```sh
./scripts/start_iphone.sh
```

腳本預設使用 iPhone 17 Pro 模擬器。若要指定其他模擬器或 API 網址，可先設定環境變數；也可使用 `flutter devices` 查詢可用裝置。

```sh
DEVICE_NAME="iPhone 17" API_BASE_URL=https://sandbar-badass-subfloor.ngrok-free.dev/api ./scripts/start_iphone.sh
```

不使用腳本時，也可以指定裝置 ID 執行 `flutter run -d <裝置ID> --dart-define=API_BASE_URL=...`。若不指定 `API_BASE_URL`，App 會使用 [api_service.dart](lib/services/api_service.dart) 中的預設 API 主機。

在 macOS 桌面啟動 App：

```powershell
powershell -ExecutionPolicy Bypass -File scripts/start_macos.ps1 -Device macos -ApiBaseUrl "https://sandbar-badass-subfloor.ngrok-free.dev/api"
```

若要直接執行 Web 目標，請確認已安裝 Chrome，再使用固定連接埠：

```sh
flutter run -d chrome --web-port 7357 --dart-define=API_BASE_URL=https://sandbar-badass-subfloor.ngrok-free.dev/api
```

此分支沒有 `scripts/start_web.ps1`；Web 請直接使用上述 Flutter 指令。

## 檢查與測試

```sh
flutter analyze
flutter test
```

在 macOS 驗證 iOS Simulator 建置（不簽署）：

```sh
flutter build ios --simulator --no-codesign
```

## 專案結構

```text
lib/
  main.dart                         # App 入口、共用控制器與主題
  models/wellness_models.dart       # 健康任務與完成紀錄模型
  screens/                          # 登入、健康總覽、AI、花園、通知、設定
  services/api_service.dart         # 認證及後端 API
  state/                            # 座椅同步與健康花園狀態
ios/                                # iOS Runner 與 Xcode 專案
test/                               # Flutter widget 與功能測試
```

## API 設定

API 主機可透過 `--dart-define=API_BASE_URL=...` 覆寫；網址可使用主機根網址或以 `/api` 結尾。執行 App 前，請確認後端服務可連線，並提供帳號、座椅及相應的 API 權限。

## 授權

本專案目前未指定授權條款。
