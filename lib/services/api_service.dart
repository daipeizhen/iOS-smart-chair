import 'dart:async';
import 'dart:convert';
import 'dart:ui';
import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;
import 'package:shared_preferences/shared_preferences.dart';

/// 登入與註冊共用的結果，失敗時保留後端錯誤碼供表單判斷。
typedef AuthResult = ({
  bool success,
  String message,
  String? email,
  String? errorCode,
});

/// 表示座椅即時狀態回傳的電池資訊。
class ChairBattery {
  const ChairBattery({
    this.present,
    this.percent,
    this.voltage,
    this.updatedAt,
  });

  final bool? present;
  final int? percent;
  final double? voltage;
  final DateTime? updatedAt;

  /// 解析電池資料；回應中沒有電池欄位時回傳 null。
  static ChairBattery? fromJson(dynamic value) {
    if (value is! Map) return null;
    final percent = value['percent'];
    final voltage = value['voltage'];
    return ChairBattery(
      present: value['present'] is bool ? value['present'] : null,
      percent: percent is num && percent >= 0 && percent <= 100
          ? percent.toInt()
          : null,
      voltage: voltage is num && voltage.isFinite && voltage >= 0
          ? voltage.toDouble()
          : null,
      updatedAt: DateTime.tryParse(value['updated_at']?.toString() ?? ''),
    );
  }

  /// 依電量與座椅連線狀態產生使用者可讀的文字。
  String label({required bool online}) {
    if (present == false) return '未偵測到電池';
    if (percent == null) return '電量未知';
    return online ? '$percent%' : '$percent%（離線前）';
  }

  /// 將已偵測且電量不高於 20% 的電池判定為低電量。
  bool get isLow => present == true && (percent ?? 100) <= 20;
}

/// 僅在同一帳號與座椅工作階段內，重用尚未取得結果的相同 AI 工作。
class AdviceJob {
  String? request;
  String? id;
  final age = Stopwatch();
}

/// 集中管理後端請求、本機認證與回應轉換。
class ApiService {
  static const Duration _aiAdviceTimeout = Duration(seconds: 180);
  static const Duration _calibrationTimeout = Duration(seconds: 60);
  static const Duration _pollInterval = Duration(seconds: 2);
  static const Duration _statusRequestTimeout = Duration(seconds: 15);
  static const String _slowAiMessage = 'AI 回覆較慢，請稍後再按一次取得結果';
  static const bool _debugHeadersEnabled = bool.fromEnvironment(
    'API_DEBUG_HEADERS',
    defaultValue: false,
  );

  /// 依執行模式決定是否記錄認證狀態。
  static bool get shouldLogHeadersDebug => kDebugMode && _debugHeadersEnabled;

  // 可透過 --dart-define=API_BASE_URL=... 覆蓋，避免寫死在程式中
  static const String baseUrl = String.fromEnvironment(
    'API_BASE_URL',
    defaultValue: 'https://sandbar-badass-subfloor.ngrok-free.dev',
  );

  static const String apiPrefix = '/api';
  static const String authTokenOverride = String.fromEnvironment('AUTH_TOKEN');

  // 組合設定的後端根網址和 API 路徑。
  static String _apiBaseUrl() {
    final trimmed = baseUrl.endsWith('/')
        ? baseUrl.substring(0, baseUrl.length - 1)
        : baseUrl;
    if (trimmed.endsWith(apiPrefix)) {
      return trimmed.substring(0, trimmed.length - apiPrefix.length);
    }
    return trimmed;
  }

  // ── 坐姿顯示名稱對照表 ──────────────────────────────────────────
  static const Map<String, String> _displayNames = {
    'normal': '姿勢正常',
    'forward': '頭部前傾',
    'left': '身體左傾',
    'right': '身體右傾',
    'recline': '過度後仰',
    'sedentary': '久坐未動',
    'empty': '無人就坐',
  };

  /// 將姿勢代碼轉成中文名稱。
  static String toDisplayName(String code) => _displayNames[code] ?? code;

  /// 將中文姿勢名稱或代碼統一為後端代碼。
  static String toPostureCode(String? value, {String fallback = ''}) {
    final normalized = value?.trim().toLowerCase() ?? '';
    for (final entry in _displayNames.entries) {
      if (entry.key == normalized || entry.value.toLowerCase() == normalized) {
        return entry.key;
      }
    }
    return switch (normalized) {
      '身體前傾' || '頭部前傾（鳥龜頭）' => 'forward',
      '左側傾斜' => 'left',
      '右側傾斜' => 'right',
      '後仰過多' => 'recline',
      '久坐過久' => 'sedentary',
      _ => fallback.trim(),
    };
  }

  /// 依姿勢代碼取得畫面配色。
  static Color postureColor(String code) => switch (code) {
    'normal' || '姿勢正常' => const Color(0xFF16A34A),
    'forward' || '頭部前傾' || '身體前傾' => const Color(0xFFDC2626),
    'left' || '身體左傾' || '左側傾斜' => const Color(0xFFEA580C),
    'right' || '身體右傾' || '右側傾斜' => const Color(0xFFC2410C),
    'recline' || '過度後仰' || '後仰過多' => const Color(0xFF2563EB),
    'sedentary' || '久坐未動' || '久坐過久' => const Color(0xFF7C3AED),
    _ => const Color(0xFF64748B),
  };

  // ── Token 管理 ──────────────────────────────────────────────
  /// 讀取目前的登入權杖。
  static Future<String?> getToken() async {
    final prefs = await SharedPreferences.getInstance();
    final savedToken = prefs.getString('auth_token');
    if (savedToken != null && savedToken.isNotEmpty) {
      return savedToken;
    }
    return authTokenOverride.isNotEmpty ? authTokenOverride : null;
  }

  /// 讀取本機記住的帳號信箱。
  static Future<String?> getUserEmail() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('user_email');
  }

  /// 依權杖判斷是否已有登入資料。
  static Future<bool> isLoggedIn() async {
    final token = await getToken();
    return token != null && token.isNotEmpty;
  }

  // 保存登入權杖及帳號信箱。
  static Future<void> _saveAuth(String token, String email) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('auth_token', token);
    await prefs.setString('user_email', email);
  }

  /// 移除本機登入權杖與帳號信箱。
  static Future<void> logout() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.remove('auth_token');
    await prefs.remove('user_email');
  }

  /// 讀取或儲存目前選擇的智慧座椅。
  static Future<String?> getSavedChairId() async {
    final prefs = await SharedPreferences.getInstance();
    return prefs.getString('last_chair_device_id');
  }

  /// 保存使用者選擇的座椅編號。
  static Future<void> saveChairId(String deviceId) async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('last_chair_device_id', deviceId);
  }

  // 組合後端請求標頭並在需要時加入認證。
  static Future<Map<String, String>> _headers({bool auth = false}) async {
    final token = await getToken();
    final headers = <String, String>{
      'Content-Type': 'application/json',
      'ngrok-skip-browser-warning': 'true',
    };
    if (auth && token != null && token.isNotEmpty) {
      headers['Authorization'] = 'Token $token';
    }
    if (shouldLogHeadersDebug) {
      debugPrint(
        'ApiService._headers -> tokenPresent=${token != null && token.isNotEmpty}, auth=$auth',
      );
    }
    return headers;
  }

  // 組合後端端點與查詢參數。
  static Uri _buildApiUri(String path, {Map<String, String>? queryParameters}) {
    final normalizedPath = path.startsWith('/') ? path.substring(1) : path;
    final uri = Uri.parse('${_apiBaseUrl()}$apiPrefix/$normalizedPath');
    final mergedQuery = <String, String>{
      ...uri.queryParameters,
      ...?queryParameters,
    };
    return uri.replace(queryParameters: mergedQuery);
  }

  // 解析 JSON 物件並處理無法解析的回應。
  static Map<String, dynamic>? _decodeJsonMap(String body) {
    try {
      final decoded = jsonDecode(body);
      return decoded is Map<String, dynamic> ? decoded : null;
    } catch (_) {
      return null;
    }
  }

  // 從不同回應欄位取得錯誤代碼。
  static String? _extractErrorCode(Map<String, dynamic>? data) {
    if (data == null) return null;
    final candidates = [data['error_code'], data['errorCode'], data['code']];
    for (final value in candidates) {
      final text = value?.toString().trim();
      if (text != null && text.isNotEmpty) {
        return text;
      }
    }
    return null;
  }

  // 從後端回應取出可呈現的訊息。
  static String _extractMessage(Map<String, dynamic>? data, String fallback) {
    if (data == null) return fallback;
    final candidates = [
      data['message'],
      data['detail'],
      data['error'],
      data['non_field_errors'],
    ];

    for (final value in candidates) {
      if (value is String && value.trim().isNotEmpty) {
        return value.trim();
      }
      if (value is List && value.isNotEmpty) {
        return value.first.toString();
      }
    }

    return fallback;
  }

  /// 後端依台灣日期統計，查詢失敗時回傳 null。
  static Future<Map<String, dynamic>?> getPostureToday() async {
    try {
      if (!await isLoggedIn()) return null;
      final res = await http
          .get(
            _buildApiUri('posture/today'),
            headers: await _headers(auth: true),
          )
          .timeout(const Duration(seconds: 10));
      if (res.statusCode != 200) return null;
      final decoded = jsonDecode(res.body);
      return decoded is Map ? decoded.cast<String, dynamic>() : null;
    } catch (_) {
      return null;
    }
  }

  /// 解析直接回傳的通知清單，或常見包裝欄位中的通知清單。
  static List<Map<String, dynamic>>? _decodeNotificationList(String body) {
    try {
      final decoded = jsonDecode(body);
      if (decoded is List) {
        return decoded
            .whereType<Map>()
            .map((item) => item.cast<String, dynamic>())
            .toList();
      }

      if (decoded is Map) {
        for (final key in ['notifications', 'items', 'results', 'data']) {
          final value = decoded[key];
          if (value is List) {
            return value
                .whereType<Map>()
                .map((item) => item.cast<String, dynamic>())
                .toList();
          }
        }
      }
    } catch (_) {
      return null;
    }

    return null;
  }

  /// 查詢帳號是否已被使用。
  static Future<bool> usernameExists(String username) async {
    try {
      final res = await http
          .get(
            _buildApiUri(
              'users/exists',
              queryParameters: {'username': username},
            ),
            headers: await _headers(),
          )
          .timeout(const Duration(seconds: 10));

      final data = _decodeJsonMap(res.body);
      if (res.statusCode == 200 && data != null) {
        final exists = data['exists'];
        if (exists is bool) return exists;
      }
      return false;
    } catch (_) {
      return false;
    }
  }

  // ── 認證 ────────────────────────────────────────────────────
  // 即使 HTTP 成功，也必須取得有效權杖才能寫入本機登入狀態。
  static Future<AuthResult> _finishAuth(
    Map<String, dynamic>? data,
    String fallbackEmail, {
    required bool isLogin,
  }) async {
    final action = isLogin ? '登入' : '註冊';
    final endpoint = isLogin ? 'login' : 'register';
    final token = data?['token'];
    if (token is! String || token.trim().isEmpty) {
      final reason = data == null ? '伺服器回應格式錯誤' : '$action回應缺少 token';
      return (
        success: false,
        message: '$reason，請檢查後端 /api/$endpoint',
        email: null,
        errorCode: null,
      );
    }
    // 登入優先採用後端信箱，註冊沿用表單填寫的信箱。
    final user = data?['user'];
    final remoteEmail = isLogin && user is Map ? user['email'] : null;
    final email = remoteEmail is String && remoteEmail.trim().isNotEmpty
        ? remoteEmail.trim()
        : fallbackEmail;
    await _saveAuth(token.trim(), email);
    return (success: true, message: '$action成功', email: email, errorCode: null);
  }

  /// 驗證帳號密碼並保存成功登入的權杖。
  static Future<AuthResult> login(String username, String password) async {
    try {
      final res = await http
          .post(
            _buildApiUri('login'),
            headers: await _headers(),
            body: jsonEncode({'username': username, 'password': password}),
          )
          .timeout(const Duration(seconds: 10));

      final data = _decodeJsonMap(res.body);
      if (res.statusCode == 200) {
        return await _finishAuth(data, username, isLogin: true);
      }
      // 閘道或路由也可能回傳 404，帳戶錯誤以後端提供的錯誤碼或訊息判斷。
      final errorCode =
          _extractErrorCode(data) ??
          (res.statusCode == 401 && data != null ? 'INVALID_PASSWORD' : null);
      final message = switch (errorCode) {
        'USER_NOT_FOUND' => '無此帳戶，請去註冊',
        'INVALID_PASSWORD' => '密碼錯誤',
        _ => _extractMessage(data, '登入服務回應異常（${res.statusCode}），請稍後再試。'),
      };
      return (
        success: false,
        message: message,
        email: null,
        errorCode: errorCode,
      );
    } catch (error) {
      // 無法連到登入服務時，請使用者先檢查網路。
      final message = switch (error) {
        TimeoutException() || http.ClientException() => '請連網',
        _ => '登入失敗：$error',
      };
      return (success: false, message: message, email: null, errorCode: null);
    }
  }

  /// 建立新帳號並處理後端的註冊結果。
  static Future<AuthResult> register(
    String username,
    String email,
    String password, {
    double? height,
    double? weight,
  }) async {
    try {
      final body = <String, dynamic>{
        'username': username,
        'email': email,
        'password': password,
      };
      if (height != null) body['height'] = height;
      if (weight != null) body['weight'] = weight;

      final res = await http
          .post(
            _buildApiUri('register'),
            headers: await _headers(),
            body: jsonEncode(body),
          )
          .timeout(const Duration(seconds: 10));

      final data = _decodeJsonMap(res.body);
      if (res.statusCode == 201 || res.statusCode == 200) {
        return await _finishAuth(data, email, isLogin: false);
      }
      final errorCode =
          _extractErrorCode(data) ??
          switch (res.statusCode) {
            409 => 'ACCOUNT_EXISTS',
            _ => null,
          };
      final message = switch (errorCode) {
        'ACCOUNT_EXISTS' => '此帳號已被註冊',
        _ => _extractMessage(
          data,
          '伺服器回應 ${res.statusCode}，內容：${res.body.isNotEmpty ? res.body.substring(0, res.body.length > 120 ? 120 : res.body.length) : '空'}',
        ),
      };
      return (
        success: false,
        message: message,
        email: null,
        errorCode: errorCode,
      );
    } on TimeoutException {
      return (
        success: false,
        message: '連線逾時，請確認 ngrok 與後端服務是否正常',
        email: null,
        errorCode: null,
      );
    } catch (error) {
      return (
        success: false,
        message: '註冊失敗：${error.toString()}',
        email: null,
        errorCode: null,
      );
    }
  }

  /// 讀取目前登入帳號的個人資料。
  static Future<Map<String, dynamic>?> getMe() async {
    try {
      final res = await http
          .get(_buildApiUri('me'), headers: await _headers(auth: true))
          .timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        return _decodeJsonMap(res.body);
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  // ── 坐姿 ────────────────────────────────────────────────────
  /// 取得後端最新一筆姿勢資料。
  static Future<Map<String, dynamic>?> getLatestPosture() async {
    try {
      if (!await isLoggedIn()) {
        return null;
      }

      final res = await http
          .get(
            _buildApiUri('posture/history', queryParameters: {'limit': '1'}),
            headers: await _headers(auth: true),
          )
          .timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        final list = jsonDecode(res.body) as List;
        return list.isNotEmpty ? list.first as Map<String, dynamic> : null;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// 取得指定筆數的坐姿歷史。
  static Future<List<Map<String, dynamic>>> getPostureHistory({
    int limit = 50,
  }) async {
    try {
      if (!await isLoggedIn()) {
        return [];
      }

      final res = await http
          .get(
            _buildApiUri(
              'posture/history',
              queryParameters: {'limit': '$limit'},
            ),
            headers: await _headers(auth: true),
          )
          .timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        return (jsonDecode(res.body) as List).cast<Map<String, dynamic>>();
      }
      return [];
    } catch (_) {
      return [];
    }
  }

  // 單次請求和重試間隔都受剩餘時間限制。
  static Duration _remainingTimeout(Duration remaining, Duration maximum) {
    return remaining < maximum ? remaining : maximum;
  }

  // 暫時連不上時回傳 null，讓呼叫端依總時限重試。
  static Future<http.Response?> _getPollingStatus(
    String path,
    Map<String, String> headers,
    Duration remaining,
  ) async {
    try {
      return await http
          .get(_buildApiUri(path), headers: headers)
          .timeout(_remainingTimeout(remaining, _statusRequestTimeout));
    } on TimeoutException {
      return null;
    } on http.ClientException {
      return null;
    }
  }

  // ── AI 建議 ──────────────────────────────────────────────────
  /// 以有效姿勢與症狀組合 AI 請求。
  static Map<String, dynamic> buildAdviceRequestBody({
    String? postureCode,
    required String userMessage,
  }) {
    final safeMessage = userMessage.trim();
    final trimmedPosture = toPostureCode(postureCode);

    final body = <String, dynamic>{};
    if (trimmedPosture.isNotEmpty && trimmedPosture != 'empty') {
      body['posture'] = trimmedPosture;
    }
    if (safeMessage.isNotEmpty) {
      body['user_message'] = safeMessage.length > 500
          ? safeMessage.substring(0, 500)
          : safeMessage;
    }
    return body;
  }

  /// 送出 AI 請求並取得建議與推薦伸展。
  static Future<
    ({
      bool success,
      String advice,
      String message,
      String? postureDisplay,
      String? posture,
      List<Map<String, dynamic>> recommendedExercises,
    })
  >
  getAdvice(
    String? postureCode, {
    String userMessage = '',
    AdviceJob? pending,
    bool Function()? isCurrent,
  }) async {
    try {
      if (!await isLoggedIn()) {
        return (
          success: false,
          advice: '',
          message: '請先登入後再取得 AI 建議。',
          postureDisplay: null,
          posture: null,
          recommendedExercises: const <Map<String, dynamic>>[],
        );
      }

      final body = buildAdviceRequestBody(
        postureCode: postureCode,
        userMessage: userMessage,
      );

      final headers = await _headers(auth: true);
      if (isCurrent?.call() == false) throw StateError('工作階段已結束');
      final request = jsonEncode(body);
      final job = pending ?? AdviceJob();
      if (job.request != request ||
          job.id == null ||
          job.age.elapsed > const Duration(minutes: 10)) {
        final submitRes = await http
            .post(_buildApiUri('agent/jobs'), headers: headers, body: request)
            .timeout(const Duration(seconds: 30));

        final submitData = _decodeJsonMap(submitRes.body);
        if (submitRes.statusCode != 202) {
          return (
            success: false,
            advice: '',
            message:
                submitData?['error']?.toString() ??
                _extractMessage(
                  submitData,
                  '送出 AI 建議失敗：${submitRes.statusCode}',
                ),
            postureDisplay: null,
            posture: null,
            recommendedExercises: const <Map<String, dynamic>>[],
          );
        }

        final jobId = submitData?['job_id']?.toString().trim() ?? '';
        if (jobId.isEmpty) {
          return (
            success: false,
            advice: '',
            message: 'AI 回應缺少任務編號。',
            postureDisplay: null,
            posture: null,
            recommendedExercises: const <Map<String, dynamic>>[],
          );
        }

        job.request = request;
        job.id = jobId;
        job.age
          ..reset()
          ..start();
      }
      final jobId = job.id!;
      void finish() {
        if (job.id == jobId) {
          job.id = null;
          job.request = null;
          job.age.stop();
        }
      }

      final polling = Stopwatch()..start();

      // 第一次立即查詢，之後每輪都等兩秒，包含逾時或斷線後的重試。
      for (
        var delay = Duration.zero;
        polling.elapsed < _aiAdviceTimeout;
        delay = _pollInterval
      ) {
        if (delay > Duration.zero) {
          await Future<void>.delayed(
            _remainingTimeout(_aiAdviceTimeout - polling.elapsed, delay),
          );
        }
        if (isCurrent?.call() == false) break;
        final remaining = _aiAdviceTimeout - polling.elapsed;
        if (remaining <= Duration.zero) break;
        final resultRes = await _getPollingStatus(
          'agent/jobs/$jobId',
          headers,
          remaining,
        );
        if (resultRes == null) continue;
        final data = _decodeJsonMap(resultRes.body);
        final status = data?['status']?.toString().toLowerCase();

        if (resultRes.statusCode == 200 && status == 'done') {
          finish();
          return (
            success: true,
            advice: data?['advice']?.toString().trim() ?? '',
            message: '取得 AI 建議成功',
            postureDisplay: data?['posture_display']?.toString(),
            posture: data?['posture']?.toString(),
            recommendedExercises: _decodeRecommendedExercises(
              data?['recommended_exercises'],
            ),
          );
        }
        if (status == 'failed') {
          finish();
          return (
            success: false,
            advice: '',
            message:
                data?['error']?.toString() ??
                _extractMessage(data, 'AI 建議生成失敗。'),
            postureDisplay: null,
            posture: null,
            recommendedExercises: const <Map<String, dynamic>>[],
          );
        }
        if (resultRes.statusCode != 200) {
          if (resultRes.statusCode == 404 || resultRes.statusCode == 410) {
            finish();
          }
          return (
            success: false,
            advice: '',
            message: _extractMessage(
              data,
              '查詢 AI 任務失敗：${resultRes.statusCode}',
            ),
            postureDisplay: null,
            posture: null,
            recommendedExercises: const <Map<String, dynamic>>[],
          );
        }
      }

      return (
        success: false,
        advice: '',
        message: _slowAiMessage,
        postureDisplay: null,
        posture: null,
        recommendedExercises: const <Map<String, dynamic>>[],
      );
    } on TimeoutException {
      return (
        success: false,
        advice: '',
        message: '送出 AI 建議逾時，請稍後再試。',
        postureDisplay: null,
        posture: null,
        recommendedExercises: const <Map<String, dynamic>>[],
      );
    } catch (error, stackTrace) {
      debugPrint('ApiService.getAdvice error: $error\n$stackTrace');
      return (
        success: false,
        advice: '',
        message: '網路錯誤，無法取得 AI 建議。',
        postureDisplay: null,
        posture: null,
        recommendedExercises: const <Map<String, dynamic>>[],
      );
    }
  }

  // 解析後端提供的伸展清單。
  static List<Map<String, dynamic>> _decodeRecommendedExercises(Object? value) {
    if (value is! List) return [];
    return value
        .whereType<Map>()
        .map((item) => item.cast<String, dynamic>())
        .where(
          (item) =>
              (item['title'] ?? item['name'])?.toString().trim().isNotEmpty ??
              false,
        )
        .take(3)
        .toList();
  }

  // ── 通知 ────────────────────────────────────────────────────
  static Future<List<Map<String, dynamic>>?> getNotificationHistory({
    int limit = 50,
    String? kind,
  }) async {
    try {
      if (!await isLoggedIn()) {
        return null;
      }

      Future<List<Map<String, dynamic>>?> fetch(String path) async {
        final res = await http
            .get(
              _buildApiUri(
                path,
                queryParameters: {'limit': '$limit', 'kind': ?kind},
              ),
              headers: await _headers(auth: true),
            )
            .timeout(const Duration(seconds: 10));

        if (res.statusCode == 200) {
          return _decodeNotificationList(res.body);
        }
        return null;
      }

      return await fetch('notification/history');
    } catch (_) {
      return null;
    }
  }

  /// 更新使用者資料（身高、體重、Email）到後端。
  static Future<bool> updateMe(Map<String, dynamic> updates) async {
    try {
      final res = await http
          .patch(
            _buildApiUri('me/update'),
            headers: await _headers(auth: true),
            body: jsonEncode(updates),
          )
          .timeout(const Duration(seconds: 10));

      if (res.statusCode == 200) {
        final data = jsonDecode(res.body) as Map<String, dynamic>;
        // 後端回傳新信箱時，同步更新本機資料。
        if (data['email'] != null) {
          await _saveAuth(await getToken() ?? '', data['email'] as String);
        }
      }
      return res.statusCode == 200;
    } catch (_) {
      return false;
    }
  }

  /// 驗證並組合索取驗證碼的欄位。
  static Map<String, String> forgotPasswordRequestPayload({
    required String username,
    required String email,
  }) {
    final safeUsername = username.trim();
    final safeEmail = email.trim();

    if (safeUsername.isEmpty || safeEmail.isEmpty) {
      throw StateError('請同時填寫電子郵件與使用者名稱');
    }

    return {'email': safeEmail, 'username': safeUsername};
  }

  /// 驗證並組合驗證碼與新密碼。
  static Map<String, String> forgotPasswordVerifyPayload({
    required String username,
    required String code,
    required String newPassword,
  }) {
    final safeUsername = username.trim();
    final safeCode = code.trim();
    final safeNewPassword = newPassword.trim();

    if (safeUsername.isEmpty || safeCode.length != 6) {
      throw StateError('請輸入帳號與 6 碼驗證碼');
    }
    if (safeNewPassword.length < 6) {
      throw StateError('新密碼至少需要 6 碼');
    }

    return {
      'username': safeUsername,
      'code': safeCode,
      'new_password': safeNewPassword,
    };
  }

  /// 忘記密碼第一步：驗證帳號＋Email 後，請後端寄出 6 碼驗證碼到信箱。
  static Future<({bool success, String message})> requestPasswordResetCode({
    required String username,
    required String email,
  }) async {
    final Map<String, String> payload;
    try {
      payload = forgotPasswordRequestPayload(username: username, email: email);
    } on StateError catch (e) {
      return (success: false, message: e.message);
    }

    try {
      final res = await http
          .post(
            _buildApiUri('auth/forgot-password/request'),
            headers: await _headers(),
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 10));

      final data = _decodeJsonMap(res.body);
      if (res.statusCode == 200) {
        return (success: true, message: _extractMessage(data, '驗證碼已寄出，請查收信箱'));
      }

      return (
        success: false,
        message: _extractMessage(
          data,
          data?['schema_error']?.toString() ?? '請求失敗：${res.statusCode}',
        ),
      );
    } on TimeoutException {
      return (success: false, message: '連線逾時，請稍後再試');
    } catch (error) {
      return (success: false, message: '請求失敗：${error.toString()}');
    }
  }

  /// 忘記密碼第二步：輸入信箱收到的驗證碼與新密碼，完成重設。
  static Future<({bool success, String message})> verifyPasswordReset({
    required String username,
    required String code,
    required String newPassword,
  }) async {
    final Map<String, String> payload;
    try {
      payload = forgotPasswordVerifyPayload(
        username: username,
        code: code,
        newPassword: newPassword,
      );
    } on StateError catch (e) {
      return (success: false, message: e.message);
    }

    try {
      final res = await http
          .post(
            _buildApiUri('auth/forgot-password/verify'),
            headers: await _headers(),
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 10));

      final data = _decodeJsonMap(res.body);
      if (res.statusCode == 200) {
        return (success: true, message: _extractMessage(data, '密碼已重設，請用新密碼登入'));
      }

      return (
        success: false,
        message: _extractMessage(
          data,
          data?['schema_error']?.toString() ?? '重設密碼失敗：${res.statusCode}',
        ),
      );
    } on TimeoutException {
      return (success: false, message: '連線逾時，請稍後再試');
    } catch (error) {
      return (success: false, message: '重設密碼失敗：${error.toString()}');
    }
  }

  /// 送出目前密碼與新密碼以更新帳號。
  static Future<({bool success, String message})> changePassword({
    required String currentPassword,
    required String newPassword,
  }) async {
    final safeCurrent = currentPassword.trim();
    final safeNew = newPassword.trim();
    if (safeCurrent.isEmpty || safeNew.isEmpty) {
      return (success: false, message: '請填寫目前密碼與新密碼');
    }

    final payload = <String, dynamic>{
      'current_password': safeCurrent,
      'new_password': safeNew,
    };

    try {
      final res = await http
          .post(
            _buildApiUri('auth/change-password'),
            headers: await _headers(auth: true),
            body: jsonEncode(payload),
          )
          .timeout(const Duration(seconds: 10));

      if (res.statusCode == 200 ||
          res.statusCode == 201 ||
          res.statusCode == 202 ||
          res.statusCode == 204) {
        return (success: true, message: '密碼已更新');
      }

      final data = _decodeJsonMap(res.body);
      return (
        success: false,
        message: _extractMessage(data, '修改密碼失敗：${res.statusCode}'),
      );
    } on TimeoutException {
      return (success: false, message: '連線逾時，請稍後再試');
    } catch (error) {
      return (success: false, message: '修改密碼失敗：${error.toString()}');
    }
  }

  /// 更新個人頭像設定。
  static Future<({bool success, String message})> updateAvatar(
    Map<String, dynamic> updates,
  ) async {
    try {
      final res = await http
          .post(
            _buildApiUri('me/avatar'),
            headers: await _headers(auth: true),
            body: jsonEncode(updates),
          )
          .timeout(const Duration(seconds: 10));

      if (res.statusCode == 200 ||
          res.statusCode == 201 ||
          res.statusCode == 202 ||
          res.statusCode == 204) {
        return (success: true, message: '頭像已更新');
      }

      final data = _decodeJsonMap(res.body);
      return (
        success: false,
        message: _extractMessage(data, '更新頭像失敗：${res.statusCode}'),
      );
    } on TimeoutException {
      return (success: false, message: '連線逾時，請稍後再試');
    } catch (error) {
      return (success: false, message: '更新頭像失敗：${error.toString()}');
    }
  }

  /// 將本地設定同步到後端（舊名稱，現在轉向 updateMe）。
  static Future<bool> saveUserSettings(Map<String, dynamic> settings) async {
    return updateMe(settings);
  }

  // ── 座椅佔用 ──────────────────────────────────────────────────────────────
  /// 向後端登記使用指定座椅。
  static Future<({bool success, bool calibrated, String message})>
  chairCheckin({String? deviceId}) async {
    try {
      final initialChair = await getSavedChairId();
      final selectedDeviceId = deviceId ?? initialChair;
      if (selectedDeviceId == null || selectedDeviceId.isEmpty) {
        return (success: false, calibrated: false, message: '請先選擇椅子');
      }

      Map<String, dynamic>? data;
      try {
        final response = await http
            .post(
              _buildApiUri('chair/checkin'),
              headers: await _headers(auth: true),
              body: jsonEncode({'device_id': selectedDeviceId}),
            )
            .timeout(const Duration(seconds: 60));
        data = _decodeJsonMap(response.body);
        if (response.statusCode < 200 || response.statusCode >= 300) {
          return (
            success: false,
            calibrated: false,
            message: _extractMessage(data, '入座失敗：${response.statusCode}'),
          );
        }
      } on TimeoutException {
        // 後端可能已完成入座，補查這次指定的椅子以確認歸屬。
        data = await getChairStatus(deviceId: selectedDeviceId);
        if (data?['mine'] != true) {
          return (success: false, calibrated: false, message: '入座逾時');
        }
      }

      if (deviceId != null && (await getSavedChairId()) != initialChair) {
        return (success: false, calibrated: false, message: '座椅已切換');
      }
      await saveChairId(selectedDeviceId);
      return (
        success: true,
        calibrated: data?['calibrated'] == true,
        message: '入座成功',
      );
    } catch (error) {
      return (success: false, calibrated: false, message: '入座失敗：$error');
    }
  }

  /// 啟動座椅校正並輪詢校正結果。
  static Future<({bool success, String message, bool calibrated, int? samples})>
  calibrateChairAuto() async {
    try {
      final startRes = await http
          .post(
            _buildApiUri('chair/calibration'),
            headers: await _headers(auth: true),
          )
          .timeout(const Duration(seconds: 60));
      var data = _decodeJsonMap(startRes.body);
      if (startRes.statusCode != 202) {
        return (
          success: false,
          message: _extractMessage(data, '校準失敗：${startRes.statusCode}'),
          calibrated: false,
          samples: null,
        );
      }

      final polling = Stopwatch()..start();
      final headers = await _headers(auth: true);
      while (polling.elapsed < _calibrationTimeout) {
        await Future<void>.delayed(
          _remainingTimeout(
            _calibrationTimeout - polling.elapsed,
            _pollInterval,
          ),
        );
        final remaining = _calibrationTimeout - polling.elapsed;
        if (remaining <= Duration.zero) break;
        final statusRes = await _getPollingStatus(
          'chair/calibration',
          headers,
          remaining,
        );
        if (statusRes == null) continue;
        data = _decodeJsonMap(statusRes.body);
        final status = data?['status']?.toString().toLowerCase();
        if (statusRes.statusCode == 200 && status == 'done') {
          final samples = data?['samples'] is num
              ? (data?['samples'] as num).toInt()
              : null;
          return (
            success: true,
            message: '校準成功',
            calibrated: true,
            samples: samples,
          );
        }
        if (status == 'failed') {
          return (
            success: false,
            message: _extractMessage(data, '校準失敗。'),
            calibrated: false,
            samples: null,
          );
        }
      }
      return (
        success: false,
        message: '校準逾時，請稍後再試。',
        calibrated: false,
        samples: null,
      );
    } on TimeoutException {
      return (
        success: false,
        message: '啟動校準逾時，請稍後再試。',
        calibrated: false,
        samples: null,
      );
    } catch (error) {
      return (
        success: false,
        message: '校準失敗：${error.toString()}',
        calibrated: false,
        samples: null,
      );
    }
  }

  /// 向後端登記離開座椅。
  static Future<void> chairCheckout() async {
    try {
      await http
          .post(
            _buildApiUri('chair/checkout'),
            headers: await _headers(auth: true),
          )
          .timeout(const Duration(seconds: 5));
    } catch (_) {}
  }

  /// 讀取所選座椅的使用及連線狀態。
  static Future<Map<String, dynamic>?> getChairStatus({
    String? deviceId,
  }) async {
    try {
      final selectedDeviceId = deviceId ?? await getSavedChairId();
      final res = await http
          .get(
            _buildApiUri(
              'chair/status',
              queryParameters:
                  selectedDeviceId != null && selectedDeviceId.isNotEmpty
                  ? {'device_id': selectedDeviceId}
                  : null,
            ),
            headers: await _headers(auth: true),
          )
          .timeout(_statusRequestTimeout);

      if (res.statusCode == 200) {
        return jsonDecode(res.body) as Map<String, dynamic>;
      }
      return null;
    } catch (error) {
      debugPrint('getChairStatus error: $error');
      return null;
    }
  }

  /// 優先讀取花園每日任務，舊版回應則取第一個非空清單。
  static Future<List<Map<String, dynamic>>> getStretchPlan() async {
    try {
      if (!await isLoggedIn()) return [];
      final response = await http
          .get(
            _buildApiUri('agent/stretch-plan'),
            headers: await _headers(auth: true),
          )
          .timeout(const Duration(seconds: 15));
      if (response.statusCode != 200) return [];
      final decoded = jsonDecode(response.body);
      List<dynamic>? pickList(Map<dynamic, dynamic> plan) {
        for (final key in [
          'tasks',
          'recommended_exercises',
          'exercises',
          'data',
        ]) {
          final value = plan[key];
          if (value is List && value.isNotEmpty) return value;
        }
        return null;
      }

      final value = decoded is List
          ? decoded
          : decoded is Map
          ? pickList(decoded)
          : null;
      if (value is! List) return [];
      return value
          .whereType<Map>()
          .map((item) => item.cast<String, dynamic>())
          .take(3)
          .toList();
    } catch (_) {
      return [];
    }
  }

  /// 回報完成的伸展任務，成功時回傳最新花園狀態。
  static Future<Map<String, dynamic>?> completeWellnessTask({
    required int exerciseId,
    required String source,
    String feedback = '',
  }) async {
    try {
      final response = await http
          .post(
            _buildApiUri('wellness/complete'),
            headers: await _headers(auth: true),
            body: jsonEncode({
              'exercise_id': exerciseId,
              'source': source,
              if (feedback.trim().isNotEmpty) 'feedback': feedback.trim(),
            }),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200 && response.statusCode != 201) {
        return null;
      }
      final decoded = jsonDecode(response.body);
      if (decoded is! Map || decoded['success'] == false) return null;
      final garden = decoded['garden'];
      return garden is Map
          ? garden.cast<String, dynamic>()
          : <String, dynamic>{};
    } catch (_) {
      return null;
    }
  }

  /// 讀取帳號的花園進度。
  static Future<Map<String, dynamic>?> getWellnessGarden() async {
    try {
      final response = await http
          .get(
            _buildApiUri('wellness/garden'),
            headers: await _headers(auth: true),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return null;
      final decoded = jsonDecode(response.body);
      return decoded is Map ? decoded.cast<String, dynamic>() : null;
    } catch (_) {
      return null;
    }
  }

  /// 讀取帳號的健康任務歷史。
  static Future<List<Map<String, dynamic>>> getWellnessHistory({
    int days = 30,
  }) async {
    try {
      final response = await http
          .get(
            _buildApiUri(
              'wellness/history',
              queryParameters: {'days': '$days'},
            ),
            headers: await _headers(auth: true),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode != 200) return [];
      final decoded = jsonDecode(response.body);
      final value = decoded is Map ? decoded['completions'] : decoded;
      return value is List
          ? value
                .whereType<Map>()
                .map((item) => item.cast<String, dynamic>())
                .toList()
          : [];
    } catch (_) {
      return [];
    }
  }

  /// 讀取目前登入使用者可選擇的座椅清單。
  static Future<List<Map<String, dynamic>>> getChairs() async {
    final response = await http
        .get(_buildApiUri('chairs'), headers: await _headers(auth: true))
        .timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) {
      final data = _decodeJsonMap(response.body);
      throw Exception(_extractMessage(data, '無法取得椅子清單：${response.statusCode}'));
    }
    final decoded = jsonDecode(response.body);
    final value = decoded is Map
        ? decoded['chairs'] ?? decoded['results']
        : decoded;
    if (value is! List) return [];
    return value
        .whereType<Map>()
        .map((item) => item.cast<String, dynamic>())
        .toList();
  }

  /// 上傳頭像圖片並讀取後端回傳的網址。
  static Future<({bool success, String message, String? avatarUrl})>
  uploadAvatar({required Uint8List bytes, required String filename}) async {
    try {
      final headers = await _headers(auth: true)
        ..remove('Content-Type');
      final request =
          http.MultipartRequest('POST', _buildApiUri('me/avatar/upload'))
            ..headers.addAll(headers)
            ..files.add(
              http.MultipartFile.fromBytes('file', bytes, filename: filename),
            );
      final response = await request.send().timeout(
        const Duration(seconds: 30),
      );
      final body = await response.stream.bytesToString();
      final data = _decodeJsonMap(body);
      if (response.statusCode == 200) {
        final avatarUrl = data?['avatar_url']?.toString().trim();
        if (avatarUrl == null || avatarUrl.isEmpty) {
          return (success: false, message: '伺服器未回傳頭像網址。', avatarUrl: null);
        }
        return (success: true, message: '頭像已更新', avatarUrl: avatarUrl);
      }
      return (
        success: false,
        message: _extractMessage(data, '更新頭像失敗：${response.statusCode}'),
        avatarUrl: null,
      );
    } on TimeoutException {
      return (success: false, message: '頭像上傳逾時，請稍後再試。', avatarUrl: null);
    } catch (error) {
      return (success: false, message: '頭像上傳失敗：$error', avatarUrl: null);
    }
  }

  /// 下載個人頭像圖片供畫面顯示。
  static Future<Uint8List?> loadAvatarBytes(String avatarUrl) async {
    try {
      final response = await http
          .get(Uri.parse(avatarUrl), headers: await _headers(auth: true))
          .timeout(const Duration(seconds: 15));
      if (response.statusCode == 200 &&
          response.bodyBytes.isNotEmpty &&
          (response.headers['content-type']?.startsWith('image/') ?? false)) {
        return response.bodyBytes;
      }
      return null;
    } catch (_) {
      return null;
    }
  }

  /// 確認密碼後刪除帳號，並清除本機登入及帳號範圍資料。
  static Future<String?> deleteAccount(String password) async {
    try {
      final response = await http
          .post(
            _buildApiUri('me/delete'),
            headers: await _headers(auth: true),
            body: jsonEncode({'password': password}),
          )
          .timeout(const Duration(seconds: 10));
      if (response.statusCode == 204) {
        final prefs = await SharedPreferences.getInstance();
        final email = prefs.getString('user_email')?.toLowerCase();
        await prefs.remove('auth_token');
        await prefs.remove('user_email');
        await prefs.remove('last_chair_device_id');
        if (email != null && email.isNotEmpty) {
          for (final key in prefs.getKeys()) {
            if (key.startsWith('settings_${email}_') ||
                key.startsWith('wellness_${email}_')) {
              await prefs.remove(key);
            }
          }
        }
        return null;
      }
      if (response.statusCode == 401) return '密碼錯誤';
      return _extractMessage(_decodeJsonMap(response.body), '刪除失敗，請稍後再試');
    } on TimeoutException {
      return '刪除逾時，請稍後再試';
    } catch (_) {
      return '無法連線，請稍後再試';
    }
  }
}
