# iOS App 後端串接

啟動模擬器與實機的步驟見 [README](README.md#在-ios-執行)。以下整理 [ApiService](lib/services/api_service.dart) 目前發出的請求。路徑都以 `/api` 為前綴。主機由 `API_BASE_URL` 指定，未設定時使用 `ApiService.baseUrl`。

## 帳號與個人設定

- [登入與註冊頁](lib/screens/auth_page.dart)透過 `POST /api/register` 送出帳號、信箱與密碼，或透過 `POST /api/login` 送出帳號與密碼。註冊表單不要求身高和體重。
- 取得非空白的字串權杖後，App 透過 SharedPreferences 保存 `auth_token` 與 `user_email`。需要認證的請求使用 `Authorization: Token <token>`。
- [設定頁](lib/screens/setting.dart)使用 `GET /api/me` 讀取個人資料。儲存時先依帳號寫入本機，已登入時再以 `PATCH /api/me/update` 送出顯示名稱及能解析為數字的身高、體重。頭像檔案使用 `POST /api/me/avatar/upload` 上傳。
- 忘記密碼時依序呼叫 `POST /api/auth/forgot-password/request` 與 `POST /api/auth/forgot-password/verify`。已登入的使用者透過 `POST /api/auth/change-password` 修改密碼。

## 座椅與健康總覽

| 操作 | App 請求 |
| --- | --- |
| 選擇座椅 | `GET /api/chairs`，依 `device_id` 篩選在線裝置並去重 |
| 入座與離座 | `POST /api/chair/checkin`、`POST /api/chair/checkout` |
| 校準 | `POST /api/chair/calibration` 啟動，需等待時用 `GET /api/chair/calibration` 查詢進度 |
| 即時狀態 | `GET /api/chair/status`，有選定座椅時附上 `device_id` 查詢參數 |
| 姿勢報表 | `GET /api/posture/today` 提供今日時間占比及評分，`GET /api/posture/history?limit=100` 僅供近期紀錄 |
| 通知 | 使用 `GET /api/notification/history`，週報以 `kind=weekly` 篩選並去重。成功空清單會清除舊資料，失敗保留上次結果 |

[座椅同步控制器](lib/state/chair_sync_controller.dart)預設每 5 秒同步。即時座椅狀態與歷史報表來自不同請求，排錯時請分別確認。

## AI 建議與健康花園

1. App 以 `POST /api/agent/jobs` 提交建議請求，取得 `job_id` 後，以 `GET /api/agent/jobs/{job_id}` 查詢結果。
2. `GET /api/agent/stretch-plan` 提供每日伸展計畫。App 接受清單，或依序讀取 `tasks`、`recommended_exercises`、`exercises`、`data` 中第一個非空清單，最多顯示三項。
3. [花園控制器](lib/state/wellness_controller.dart)透過 `POST /api/wellness/complete` 送出動作編號、來源與回饋。後端確認成功才更新本機完成紀錄。
4. `GET /api/wellness/history` 與 `GET /api/wellness/garden` 分別提供完成紀錄與花園進度。

連線或資料異常時，請參閱 [iOS 連線排查](BACKEND_DIAGNOSIS.md)。
