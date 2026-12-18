# Smart Chair

以 Flutter / Dart 開發的智慧座椅應用程式，主要目標平台為 iOS。App 透過 REST API 取得帳號、座椅狀態、坐姿歷史與健康介入資料。

## 功能

- **健康總覽**：合併儀表板與報表，顯示目前坐姿、分數、風險、就座時間、座椅連線與電量，以及姿勢分布、平均分數與穩定度。
- **座椅管理**：登入後選擇線上座椅、入座、同步狀態與執行坐姿校準。
- **AI 姿勢建議**：依目前姿勢及選填的症狀描述取得建議，呈現推薦伸展與影片連結。
- **健康花園**：查看每日伸展任務與示範影片，完成後立即回饋身體感受，追蹤點數、等級、連續天數及完成紀錄。
- **通知**：檢視姿勢提醒及週報，支援篩選與重新同步。
- **帳號與設定**：登入、註冊、忘記密碼、個人資料、頭像上傳、座椅切換、密碼更新及帳號刪除。
- **平台介面**：iOS 使用 Cupertino 頁面轉場。主頁寬度小於 600 邏輯像素時，分頁列位於底部。較寬的畫面（例如部分 iPad 或橫向畫面）改用頂部導覽。
- **主頁操作**：登入後，右上角齒輪開啟個人設定，旁邊的登出按鈕結束目前帳號工作階段。

## 使用流程

### 登入與座椅同步

1. 登入或註冊後，App 會檢查伺服器回傳的權杖。只有取得有效的非空字串才會儲存登入狀態。
2. 登入頁和設定頁共用[座椅選擇器](lib/widgets/chair_picker.dart)。清單只顯示在線且有編號的座椅，去除編號前後空白後，同一編號只保留第一筆在線資料。上次選擇的座椅仍在線時會優先勾選。
3. [座椅控制器](lib/state/chair_sync_controller.dart)啟動自動同步後，預設每 5 秒更新一次。切換座椅或停止同步後，舊請求的結果會被忽略，避免覆蓋目前的資料。

### AI 建議與健康花園

- 取得 **AI 建議**時，可以只填寫症狀描述。若後端仍在處理，App 會輪詢進度。AI 建議的等待上限為 180 秒，看到回覆較慢的提示時可稍後再次查詢。
- 查看**每日任務**時，花園優先使用後端提供的每日計畫，最多顯示 3 項。提供影片的任務會保留播放按鈕，完成後仍可重看。App 優先開啟 `video_url`，網址無效時再嘗試 `youtube_url`。
- 完成伸展後可直接點選任務卡的完成按鈕，或在已接受的推薦任務點選「完成伸展並回饋」。選擇「更放鬆」、「差不多」或「仍然緊繃」即可送出，無須等待倒數。
- **同一任務每天只能記錄一次**。後端確認完成後，App 才寫入紀錄，並優先採用後端回傳的點數和連續天數。缺少動作編號的內建備用任務可供參考，無法記錄或加分。

個人設定與花園紀錄依帳號分開儲存。切換帳號時會重新載入對應設定，花園更換控制器時也會解除舊監聽。

## 技術

- Flutter；Dart SDK `^3.11.1`
- `http`、`shared_preferences`：REST API 與本機狀態保存
- `fl_chart`：坐姿分布圖表
- `file_picker`：選取頭像圖片
- `url_launcher`：開啟推薦影片

## 開發環境

- Flutter SDK（包含符合 `pubspec.yaml` 限制的 Dart SDK）
- iOS 開發需使用 macOS、Xcode 及 iOS Simulator；實機安裝需設定 Apple Development Team 與簽署設定
- [Xcode 專案](ios/Runner.xcodeproj/project.pbxproj)設定的最低部署版本為 iOS 13.0

## 在 iOS 執行

在 macOS 的專案根目錄執行以下指令，安裝依賴並列出已安裝的可用模擬器。

```sh
flutter pub get
xcrun simctl list devices available
```

### iPhone 模擬器

[啟動腳本](scripts/start_iphone.sh)預設啟動 iPhone 17 Pro，等待模擬器就緒後執行 Flutter。

```sh
./scripts/start_iphone.sh
```

若清單中的裝置名稱不同，請將下方範例換成可用的名稱或 UDID。相同名稱出現在多個 iOS 版本時，建議使用 UDID。

```sh
DEVICE_NAME="iPhone 17" ./scripts/start_iphone.sh
```

腳本預設沿用 [ApiService](lib/services/api_service.dart) 的主機。若要連接其他環境，請將範例網址替換為實際後端。

```sh
API_BASE_URL="https://api.example.com" ./scripts/start_iphone.sh
```

### iPhone 實機

連接並信任開發用 Mac，開啟 [Runner 工作區](ios/Runner.xcworkspace)，在 Runner target 的 Signing & Capabilities 選擇 Team，確認 Bundle Identifier 可供該團隊簽署。

```sh
open ios/Runner.xcworkspace
flutter devices
```

將 `<裝置ID>` 替換為清單中的 iPhone ID，再執行 `flutter run -d "<裝置ID>"`。需要切換後端時，在指令末尾加上 `--dart-define=API_BASE_URL=https://api.example.com` 並替換網址。

## 自動建置與部署

推送至 `main` 或在 GitHub Actions 手動執行對應工作流程時，會使用 Flutter `3.44.8` 建置。

| 工作流程 | 產出與用途 |
| --- | --- |
| [iOS 原生版](.github/workflows/ios-auto-release.yml) | 建置未簽署的 Release 版，將 `Runner.app` 打包為 `SmartChair-iOS-unsigned.zip`。可在 Actions 的 `SmartChair-iOS-Build` 下載，保留 30 天。實機安裝仍需簽署。 |
| [Web／PWA](.github/workflows/firebase-hosting-merge.yml) | 執行 `flutter build web --release`，依 [Firebase 設定](firebase.json) 將 `build/web` 發布至 `smartchair-ios-pwa` 的正式 Hosting 頻道。 |

PWA 部署需要 GitHub Actions Secret `FIREBASE_SERVICE_ACCOUNT_SMARTCHAIR_IOS_PWA`。兩個工作流程目前都使用程式內建的 API 主機，本機啟動時傳入的網址只影響該次執行。

## 檢查與測試

```sh
flutter analyze
flutter test
```

目前的 26 項自動化測試分布於以下檔案。

| 測試檔案 | 涵蓋行為 |
| --- | --- |
| [widget_test.dart](test/widget_test.dart) | 登入與註冊回應、離線提示、座椅去重與預選、切換座椅時的同步、密碼與 AI 請求 |
| [wellness_plan_test.dart](test/wellness_plan_test.dart) | 每日任務選取、舊版回應相容性、重新載入後的點數、備用任務限制 |
| [stretch_video_test.dart](test/stretch_video_test.dart) | 影片網址備援、已完成任務的影片按鈕、花園控制器切換與監聽清理 |

測試使用模擬回應驗證後端互動。上線前仍需用實機與實際後端確認座椅連線、校準、外部影片播放和任務獎勵同步。

在 macOS 驗證 iOS Simulator 建置（不簽署）：

```sh
flutter build ios --simulator --debug
```

## 專案結構

```text
lib/
  main.dart                         # App 入口、共用控制器與主題
  models/wellness_models.dart       # 健康任務與完成紀錄模型
  screens/                          # 登入、健康總覽、AI、花園、通知、設定
  services/api_service.dart         # 認證及後端 API
  state/                            # 座椅同步與健康花園狀態
  widgets/                          # 共用座椅選擇器與伸展影片按鈕
assets/                             # 字型與花園圖示
scripts/                            # start_iphone.sh 用於啟動 iPhone 模擬器
.github/workflows/                  # iOS 建置與 Firebase Hosting 部署
ios/                                # iOS Runner 與 Xcode 專案
test/                               # Flutter widget 與功能測試
```

## API 設定

API 主機可透過 `--dart-define=API_BASE_URL=...` 覆寫；網址可使用主機根網址或以 `/api` 結尾。執行 App 前，請確認後端服務可連線，並提供帳號、座椅及相應的 API 權限。

更多後端資訊可參閱[串接說明](BACKEND_INTEGRATION.md)與[問題排查](BACKEND_DIAGNOSIS.md)。

## 授權

本專案目前未指定授權條款。
