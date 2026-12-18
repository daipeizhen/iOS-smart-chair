# iOS 連線排查

## 確認執行環境

1. 依 [iOS 啟動說明](README.md#在-ios-執行)確認裝置與 API 主機。變更 `API_BASE_URL` 後，停止目前的 Flutter 行程再重新啟動。
2. 在實機上，`localhost` 指向 iPhone 本身。若後端在 Mac 上執行，請使用手機能連線的 HTTPS 網址。
3. 核對 [ApiService](lib/services/api_service.dart) 的主機及 `/api` 前綴。自訂網址可包含結尾的 `/api`，避免手動重複附加。

## 依症狀檢查

| 症狀 | 優先檢查 |
| --- | --- |
| 登入回傳 404 | 確認請求到達正確的 `POST /api/login`。若收到 HTML 或閘道錯誤，先查主機與路由。 |
| 登入後沒有個人資料 | 查看 `GET /api/me` 的狀態碼。若為 401 或 403，確認帳號權限及權杖是否有效，重新登入後再試。 |
| 找不到座椅 | 查看 `GET /api/chairs` 是否包含 `online: true` 且 `device_id` 非空白的項目。 |
| 即時狀態和報表不同 | 核對 `/api/chair/status` 的座椅編號及 `/api/posture/history` 的資料時間，兩者更新時間可能不同。 |
| AI 建議逾時 | 確認建立工作時有收到 `job_id`，再查看對應工作的輪詢結果。 |
| 伸展完成後沒有加分 | 檢查是否已有當日紀錄、動作是否有數字編號，以及 `POST /api/wellness/complete` 是否成功。 |

回報問題時請附上裝置、iOS 版本、發生時間、請求方法、路徑、HTTP 狀態碼及去識別化的錯誤訊息。請勿附上權杖、密碼或個人健康資料。完整請求清單見[後端串接說明](BACKEND_INTEGRATION.md)。
