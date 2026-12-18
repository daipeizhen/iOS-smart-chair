import 'dart:async';
import 'package:flutter/material.dart';
import '../services/api_service.dart';

/// 保存座椅回報的電池資料。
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

  /// 判斷已回報的電量是否低於或等於門檻。
  bool get isLow => present == true && percent != null && percent! <= 20;

  /// 根據連線和電量資料產生顯示文字。
  String label({required bool online}) {
    if (present == false) return '未偵測到電池';
    if (percent == null) return online ? '電量未知' : '離線';
    return online ? '$percent%' : '$percent%（離線前）';
  }

  /// 將後端電池欄位轉成座椅電池資料。
  static ChairBattery? fromJson(dynamic value) {
    if (value is! Map) return null;
    final map = value.cast<String, dynamic>();
    return ChairBattery(
      present: map['present'] as bool?,
      percent: (map['percent'] as num?)?.toInt(),
      voltage: (map['voltage'] as num?)?.toDouble(),
      updatedAt: DateTime.tryParse(
        map['updated_at']?.toString() ?? '',
      )?.toLocal(),
    );
  }
}

/// 同步座椅狀態、坐姿歷史和提醒。
class ChairSyncController extends ChangeNotifier {
  ChairSyncController() : sessionOpenedAt = null;

  String postureLabel = '';
  String postureCode = '';
  int postureScore = 0;
  bool isGoodPosture = false;
  String latestAdvice = '等待後端資料同步';
  DateTime? sessionOpenedAt;
  DateTime updatedAt = DateTime.now();
  DateTime lastBackendSyncAt = DateTime.now();
  bool _lastPostureWasSedentary = false;
  ChairBattery? chairBattery;
  bool chairOnline = false;
  DateTime? _lastAutoCheckoutPromptAt;
  Future<void>? _activeSync;
  // 切換座椅或停止同步時遞增，讓尚未返回的舊請求失效。
  int _syncGeneration = 0;
  bool notificationHistoryLoaded = false;

  Timer? _syncTimer;

  final List<Map<String, dynamic>> notifications = [];
  final List<Map<String, dynamic>> postureHistory = [];

  /// 回報背景同步計時器是否運作。
  bool get isAutoSyncing => _syncTimer?.isActive ?? false;

  /// 更新即時姿勢和對應的分數。
  void updatePosture({
    required String code,
    required String label,
    required int score,
    required String advice,
    required bool isGood,
  }) {
    postureCode = code;
    postureLabel = label;
    postureScore = score;
    isGoodPosture = isGood;
    latestAdvice = advice;
    updatedAt = DateTime.now();

    addPostureHistory(label: label, score: score, isGood: isGood);
    if (!isGood) addPostureNotification(label);

    notifyListeners();
  }

  /// 附加一筆坐姿歷史紀錄。
  void addPostureHistory({
    required String label,
    required int score,
    required bool isGood,
  }) {
    postureHistory.add({
      'label': label,
      'score': score,
      'isGood': isGood,
      'time': DateTime.now(),
    });
    if (postureHistory.length > 100) postureHistory.removeAt(0);
  }

  /// 將姿勢事件加入通知資料。
  void addPostureNotification(String posture) {
    final now = TimeOfDay.now();
    final timeText =
        '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';

    notifications.insert(0, {
      'title': posture,
      'time': timeText,
      'occurredAt': DateTime.now(),
      'message': '坐姿提醒：請調整坐姿。',
      'icon': Icons.warning_amber_rounded,
      'color': ApiService.postureColor(posture),
    });

    if (notifications.length > 20) notifications.removeLast();
  }

  /// 清空目前帳號的通知。
  void clearNotifications() {
    notifications.clear();
    notifyListeners();
  }

  /// 清空目前帳號的坐姿歷史。
  void clearPostureHistory() {
    postureHistory.clear();
    notifyListeners();
  }

  /// 記錄本次使用座椅的開始時間。
  void startSession() {
    if (sessionOpenedAt == null) {
      sessionOpenedAt = DateTime.now();
      notifyListeners();
    }
  }

  /// 清除本次座椅使用時間。
  void stopSession() {
    sessionOpenedAt = null;
    _lastPostureWasSedentary = false;
    notifyListeners();
  }

  /// 重設座椅及使用者的同步資料。
  void clearUserData() {
    _syncGeneration++;
    postureLabel = '';
    postureCode = '';
    postureScore = 0;
    isGoodPosture = false;
    latestAdvice = '等待後端資料同步';
    chairBattery = null;
    chairOnline = false;
    sessionOpenedAt = null;
    _lastPostureWasSedentary = false;
    notifications.clear();
    postureHistory.clear();
    _lastAutoCheckoutPromptAt = null;
    notificationHistoryLoaded = false;
    notifyListeners();
  }

  /// 限制離座提示重複出現的頻率。
  bool tryAcquireAutoCheckoutPrompt() {
    final now = DateTime.now();
    final lastPrompt = _lastAutoCheckoutPromptAt;
    if (lastPrompt != null &&
        now.isBefore(lastPrompt.add(const Duration(minutes: 15)))) {
      return false;
    }
    _lastAutoCheckoutPromptAt = now;
    return true;
  }

  @override
  void dispose() {
    stopAutoSync();
    super.dispose();
  }

  /// 啟動定期後端同步，讓介面反映座椅狀態。
  void startAutoSync({Duration interval = const Duration(seconds: 5)}) {
    _syncTimer?.cancel();
    _syncTimer = Timer.periodic(interval, (_) async {
      await _pullFromServer();
    });
    // 啟動輪詢時先同步一次。
    _pullFromServer();
  }

  /// 手動同步後端資料。
  Future<void> refreshFromServer() async {
    await _pullFromServer();
  }

  /// 取消輪詢並使進行中的舊週期失效。
  void stopAutoSync() {
    _syncTimer?.cancel();
    _syncTimer = null;
    _syncGeneration++;
  }

  // 手動同步與背景同步共用進行中的請求，等待同一批結果。
  Future<void> _pullFromServer() {
    return _activeSync ??= _loadFromServer().whenComplete(() {
      _activeSync = null;
    });
  }

  Future<void> _loadFromServer() async {
    final syncGeneration = _syncGeneration;
    try {
      final chairId = await ApiService.getSavedChairId();
      final history = await ApiService.getPostureHistory(limit: 100);
      final notificationHistory = await ApiService.getNotificationHistory(
        limit: 50,
      );
      final chairStatus = await ApiService.getChairStatus(deviceId: chairId);
      final currentChairId = await ApiService.getSavedChairId();
      // 換椅或登出期間，舊請求的結果不能覆蓋目前狀態。
      if (syncGeneration != _syncGeneration || chairId != currentChairId) return;
      chairOnline = chairStatus?['online'] == true;
      if (chairStatus != null) {
        chairBattery = ChairBattery.fromJson(chairStatus['battery']);
      }

      // 歷史坐姿只供紀錄頁使用，即時狀態只讀取座椅回報。
      if (chairStatus != null && chairOnline) {
        _applyPosturePayload(chairStatus);
      } else {
        postureCode = '';
        postureLabel = '無人就坐';
        postureScore = 0;
        isGoodPosture = false;
        latestAdvice = '等待後端資料同步';
        sessionOpenedAt = null;
        _lastPostureWasSedentary = false;
      }

      // 將後端坐姿歷史轉成畫面使用的格式。
      postureHistory.clear();
      for (final item in history) {
        final label =
            item['posture'] as String? ?? item['label'] as String? ?? '未知';
        final score = (item['score'] as int?) ?? ApiService.toScore(label);
        final isGood = label == 'normal' || label == '姿勢正常';
        final parsedTime = DateTime.tryParse(
          item['timestamp']?.toString() ?? '',
        )?.toLocal();
        postureHistory.add({
          'code': label,
          'label': ApiService.toDisplayName(label),
          'score': score,
          'isGood': isGood,
          'time': parsedTime ?? DateTime.now(),
        });
      }

      lastBackendSyncAt = DateTime.now();

      // 以後端通知歷史更新本機通知。
      notifications.clear();
      for (final n in notificationHistory) {
        final notificationId = n['id']?.toString();
        final displayPosture = _notificationPostureLabel(n);
        final kind = n['kind']?.toString() ?? 'posture';
        final isWeekly = kind == 'weekly';
        final title = isWeekly
            ? '週報'
            : kind == 'auto_checkout'
            ? '自動離座'
            : displayPosture;
        final message = _notificationMessage(n, displayPosture);
        final time = _notificationTime(n);
        final color = isWeekly
            ? const Color(0xFF0891B2)
            : kind == 'auto_checkout'
            ? const Color(0xFFB45309)
            : ApiService.postureColor(displayPosture);
        notifications.add({
          'id': notificationId,
          'title': title,
          'time': time.isNotEmpty ? time : _formatNow(),
          'occurredAt': _notificationDateTime(n),
          'message': message,
          'kind': kind,
          'icon': Icons.notifications_active_rounded,
          'color': color,
        });
      }
      notificationHistoryLoaded = true;

      notifyListeners();
    } catch (_) {
      // 同步失敗時保留上次成功載入的資料。
    }
  }

  // 將目前時間轉成通知顯示格式。
  String _formatNow() {
    final now = TimeOfDay.now();
    return '${now.hour.toString().padLeft(2, '0')}:${now.minute.toString().padLeft(2, '0')}';
  }

  // 套用後端回傳的即時姿勢與狀態。
  void _applyPosturePayload(Map<String, dynamic> payload) {
    final source = _postureSource(payload);
    final occupied = _occupiedFrom(payload) ?? _occupiedFrom(source);
    final inUseBySomeoneElse =
        occupied == true && (payload['mine'] ?? source['mine']) == false;
    final code = inUseBySomeoneElse
        ? ''
        : _postureCodeFrom(source, occupied: occupied);
    final displayName = inUseBySomeoneElse
        ? '使用中'
        : code.isEmpty
        ? '等待坐姿資料'
        : ApiService.toDisplayName(code);
    final hasPosture = code.isNotEmpty && code != 'empty';
    final score = !hasPosture
        ? 0
        : _intValue(source['score']) ?? ApiService.toScore(code);
    final isSedentary = code == 'sedentary';
    final shouldResetTimer =
        _lastPostureWasSedentary && !isSedentary && code.isNotEmpty;

    postureCode = code;
    postureLabel = displayName;
    postureScore = score;
    isGoodPosture = code == 'normal';
    latestAdvice = !hasPosture
        ? displayName
        : source['physio_advice']?.toString() ??
              source['advice']?.toString() ??
              (isGoodPosture ? '目前姿勢良好，請繼續維持。' : '請依照後端建議調整姿勢。');

    if (code == 'empty' || inUseBySomeoneElse) {
      sessionOpenedAt = null;
    } else if (hasPosture && (sessionOpenedAt == null || shouldResetTimer)) {
      sessionOpenedAt = DateTime.now();
    }

    _lastPostureWasSedentary = isSedentary;
  }

  // 找出回應中實際存放姿勢欄位的位置。
  Map<String, dynamic> _postureSource(Map<String, dynamic> payload) {
    for (final key in ['latest', 'current', 'posture_data', 'data']) {
      final value = payload[key];
      if (value is Map) {
        return value.cast<String, dynamic>();
      }
    }
    return payload;
  }

  bool? _occupiedFrom(Map<String, dynamic> payload) {
    final value =
        payload['occupied'] ?? payload['is_occupied'] ?? payload['active'];
    return value is bool ? value : null;
  }

  // 從即時回報中取出有效的坐姿代碼。
  String _postureCodeFrom(Map<String, dynamic> payload, {bool? occupied}) {
    if (occupied == false) return 'empty';

    for (final key in [
      'posture',
      'posture_code',
      'current_posture',
      'status',
      'state',
      'label',
    ]) {
      final value = payload[key]?.toString().trim().toLowerCase();
      if (value == 'unoccupied' || value == 'none' || value == 'no_data') {
        return 'empty';
      }
      final code = ApiService.toPostureCode(value);
      if (code.isNotEmpty) return code;
    }

    return occupied == true ? '' : 'empty';
  }

  // 讀取後端以數字或字串回傳的整數。
  int? _intValue(Object? value) {
    if (value is int) return value;
    if (value is num) return value.toInt();
    return int.tryParse(value?.toString() ?? '');
  }

  // 選出通知要顯示的姿勢名稱。
  String _notificationPostureLabel(Map<String, dynamic> item) {
    final message =
        item['message']?.toString().trim() ??
        item['content']?.toString().trim() ??
        item['description']?.toString().trim() ??
        '';
    if (message.startsWith('【每週坐姿報告】')) {
      return '週報';
    }

    for (final key in ['posture', 'posture_code', 'posture_display', 'label']) {
      final raw = item[key]?.toString().trim();
      if (raw != null && raw.isNotEmpty) {
        final displayName = ApiService.toDisplayName(raw);
        if (displayName != '姿勢正常' &&
            displayName != 'normal' &&
            displayName != 'notification' &&
            displayName != 'alert') {
          return displayName;
        }
      }
    }

    final parsed = RegExp(
      r'坐姿(?:提醒|通知)\s*[:：]\s*([^，。,.]+)',
    ).firstMatch(message);
    if (parsed != null) {
      return parsed.group(1)?.trim() ?? '姿勢提醒';
    }

    final quoted = RegExp(r'目前姿勢為[「"]([^」"]+)[」"]').firstMatch(message);
    if (quoted != null) {
      return quoted.group(1)?.trim() ?? '姿勢提醒';
    }

    return '姿勢提醒';
  }

  // 依後端通知內容產生顯示文字。
  String _notificationMessage(Map<String, dynamic> item, String postureLabel) {
    final message =
        item['message']?.toString().trim() ??
        item['content']?.toString().trim() ??
        item['description']?.toString().trim();
    if (message != null && message.isNotEmpty) {
      if (message.startsWith('【每週坐姿報告】') ||
          item['kind']?.toString() == 'weekly' ||
          item['kind']?.toString() == 'auto_checkout') {
        return message;
      }
      final cleaned = message
          .replaceAll('通知', '提醒')
          .replaceAll(RegExp(r'^坐姿提醒\s*[:：]\s*'), '');
      return '坐姿提醒：$cleaned';
    }

    if (item['kind']?.toString() == 'auto_checkout') {
      return '椅子已自動離座，請重新入座以繼續監測。';
    }
    return '坐姿提醒：$postureLabel，請調整坐姿。';
  }

  // 格式化通知顯示時間。
  String _notificationTime(Map<String, dynamic> item) {
    final raw =
        item['timestamp']?.toString() ??
        item['created_at']?.toString() ??
        item['createdAt']?.toString() ??
        item['time']?.toString() ??
        '';
    if (raw.isEmpty) return '';

    final parsed = DateTime.tryParse(raw)?.toLocal();
    if (parsed == null) return raw;

    final now = DateTime.now();
    if (parsed.year == now.year &&
        parsed.month == now.month &&
        parsed.day == now.day) {
      return '${parsed.hour.toString().padLeft(2, '0')}:${parsed.minute.toString().padLeft(2, '0')}';
    }

    return '${parsed.month.toString().padLeft(2, '0')}-${parsed.day.toString().padLeft(2, '0')} ${parsed.hour.toString().padLeft(2, '0')}:${parsed.minute.toString().padLeft(2, '0')}';
  }

  // 解析通知日期以供排序或篩選。
  DateTime _notificationDateTime(Map<String, dynamic> item) {
    final raw =
        item['timestamp']?.toString() ??
        item['created_at']?.toString() ??
        item['createdAt']?.toString() ??
        item['time']?.toString() ??
        '';
    return DateTime.tryParse(raw)?.toLocal() ?? DateTime.now();
  }
}
