import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/wellness_models.dart';
import '../services/api_service.dart';

/// 管理每日健康介入任務、完成紀錄、點數與連續天數。
class WellnessController extends ChangeNotifier {
  // 提供後端任務清單不可用時的預設伸展任務。
  static const _fallbackTasks = <WellnessTask>[
    WellnessTask(
      id: 'neck-reset',
      title: '頸部回正呼吸',
      description: '下巴微收、肩膀放鬆，配合三次慢呼吸。',
      postureCode: 'forward',
      durationSeconds: 45,
      points: 10,
    ),
    WellnessTask(
      id: 'side-open',
      title: '側身開展',
      description: '身體向相反側延展，讓腰側恢復活動度。',
      postureCode: 'left',
      durationSeconds: 40,
      points: 10,
    ),
    WellnessTask(
      id: 'side-balance',
      title: '左右平衡伸展',
      description: '雙腳踩穩，軀幹回到中央，左右各停留一次。',
      postureCode: 'right',
      durationSeconds: 40,
      points: 10,
    ),
    WellnessTask(
      id: 'chest-open',
      title: '胸口開展',
      description: '雙手向後延伸，打開胸腔並保持自然呼吸。',
      postureCode: 'recline',
      durationSeconds: 45,
      points: 10,
    ),
    WellnessTask(
      id: 'stand-reset',
      title: '起身重置',
      description: '離開座位走動一下，讓久坐狀態重新開始。',
      postureCode: 'sedentary',
      durationSeconds: 60,
      points: 15,
    ),
    WellnessTask(
      id: 'posture-check',
      title: '姿勢覺察練習',
      description: '確認腳掌、骨盆、肩膀與頭部位於穩定軸線。',
      postureCode: 'normal',
      durationSeconds: 30,
      points: 8,
    ),
  ];

  String _scope = 'guest';
  int points = 0;
  int streak = 0;
  String? activeTaskId;
  String? latestFeedback;
  List<WellnessTask> _dailyTasks = _fallbackTasks;
  final List<WellnessRecord> records = [];
  final Set<String> _aiTaskKeys = {};

  /// 提供唯讀的每日任務清單。
  List<WellnessTask> get tasks => List.unmodifiable(_dailyTasks);
  int get level => points ~/ 100 + 1;
  int get pointsInLevel => points % 100;
  double get growthProgress => pointsInLevel / 100;

  /// 為目前姿勢挑選對應任務。
  WellnessTask taskForPosture(String code) => _dailyTasks.firstWhere(
    (task) => task.postureCode == code,
    orElse: () => _dailyTasks.last,
  );

  /// 以任務編號查找歷史顯示名稱。
  String taskTitleForRecord(String id) =>
      _dailyTasks
          .where((task) => task.id == id)
          .map((task) => task.title)
          .firstOrNull ??
      '伸展任務';

  /// 以本機日期統計今日完成的任務。
  int get completedTodayCount {
    final today = _dateKey(DateTime.now());
    return records.where((record) => record.dateKey == today).length;
  }

  /// 查詢指定任務今天是否已完成。
  bool isCompletedToday(String taskId) => records.any(
    (record) =>
        record.taskId == taskId && record.dateKey == _dateKey(DateTime.now()),
  );

  /// 切換帳號作用域後，重新載入個別持久化資料與後端花園狀態。
  Future<void> initialize(String? userScope) async {
    final normalized = userScope?.trim().toLowerCase();
    _scope = normalized == null || normalized.isEmpty ? 'guest' : normalized;
    final prefs = await SharedPreferences.getInstance();
    points = prefs.getInt(_key('points')) ?? 0;
    streak = prefs.getInt(_key('streak')) ?? 0;
    activeTaskId = prefs.getString(_key('activeTaskId'));
    latestFeedback = prefs.getString(_key('latestFeedback'));
    records
      ..clear()
      ..addAll(_decodeRecords(prefs.getString(_key('records'))));
    await refreshDailyTasks();
    if (await ApiService.isLoggedIn()) {
      final history = await ApiService.getWellnessHistory();
      for (final item in history) {
        final id = item['exercise_id']?.toString();
        final date = item['date']?.toString();
        if (id == null ||
            date == null ||
            records.any((r) => r.taskId == id && r.dateKey == date)) {
          continue;
        }
        records.add(
          WellnessRecord(
            taskId: id,
            dateKey: date,
            completedAt:
                DateTime.tryParse(item['completed_at']?.toString() ?? '') ??
                DateTime.now(),
            feedback: item['feedback']?.toString() ?? '',
            points: 0,
          ),
        );
      }
      final garden = await ApiService.getWellnessGarden();
      if (garden != null) {
        points = (garden['points'] as num?)?.toInt() ?? points;
        streak = (garden['streak'] as num?)?.toInt() ?? streak;
      }
    }
    _recalculateStreak();
    await _persist();
    notifyListeners();
  }

  /// 取得後端的每日伸展計畫。
  Future<void> refreshDailyTasks() async {
    final exercises = await ApiService.getStretchPlan();
    if (exercises.isNotEmpty) {
      _dailyTasks = exercises.take(6).map((exercise) {
        final title =
            exercise['name']?.toString() ??
            exercise['title']?.toString() ??
            'AI 伸展任務';
        final rawDuration =
            exercise['duration_sec'] ?? exercise['duration_seconds'];
        final duration = rawDuration is num
            ? rawDuration.toInt()
            : int.tryParse('$rawDuration') ?? 45;
        final rawId = exercise['id']?.toString();
        return WellnessTask(
          id: rawId?.isNotEmpty == true ? rawId! : 'ai-${title.hashCode}',
          title: title,
          description:
              exercise['description']?.toString() ??
              exercise['reps']?.toString() ??
              '依照建議完成伸展動作。',
          postureCode: 'ai',
          durationSeconds: duration.clamp(15, 300),
          points: 10,
          exerciseId: int.tryParse(rawId ?? ''),
        );
      }).toList();
    } else {
      _dailyTasks = _fallbackTasks
          .where((task) => !_aiTaskKeys.contains(task.id))
          .toList();
    }
    notifyListeners();
  }

  /// 避免花園每日任務重複呈現 AI 頁已推薦的同一伸展。
  void setAiAdviceTasks(List<Map<String, dynamic>> exercises) {
    _aiTaskKeys
      ..clear()
      ..addAll(
        exercises
            .expand(
              (item) => [
                item['id']?.toString(),
                item['name']?.toString(),
                item['title']?.toString(),
              ],
            )
            .whereType<String>()
            .map(
              (value) => value.toLowerCase().replaceAll(
                RegExp(r'[^a-z0-9\u4e00-\u9fff]'),
                '',
              ),
            ),
      );
    notifyListeners();
  }

  /// 記錄使用者目前選擇的任務。
  Future<void> acceptTask(WellnessTask task) async {
    activeTaskId = task.id;
    await _persist();
    notifyListeners();
  }

  /// 清除目前進行中的任務。
  Future<void> cancelTask() async {
    activeTaskId = null;
    await _persist();
    notifyListeners();
  }

  /// 完成任務；若任務來自後端伸展計畫，需先成功回報後端。
  Future<bool> completeTask(WellnessTask task, {String feedback = '完成'}) async {
    if (isCompletedToday(task.id)) return false;
    Map<String, dynamic>? garden;
    if (task.exerciseId != null) {
      garden = await ApiService.completeWellnessTask(
        exerciseId: task.exerciseId!,
        source: 'daily',
        feedback: feedback,
      );
      if (garden == null) return false;
    }
    final today = _dateKey(DateTime.now());
    final firstToday = !records.any((record) => record.dateKey == today);
    final earned = task.points + (firstToday ? 5 : 0);
    records.insert(
      0,
      WellnessRecord(
        taskId: task.id,
        dateKey: today,
        completedAt: DateTime.now(),
        feedback: feedback,
        points: earned,
      ),
    );
    if (garden != null) {
      points = (garden['points'] as num?)?.toInt() ?? points + earned;
      streak = (garden['streak'] as num?)?.toInt() ?? streak;
    } else {
      points += earned;
      _recalculateStreak();
    }
    activeTaskId = null;
    latestFeedback = feedback;
    await _persist();
    notifyListeners();
    return true;
  }

  // 依帳號隔離本機花園資料。
  String _key(String field) => 'wellness_${_scope}_$field';
  // 將日期轉為完成紀錄使用的年月日格式。
  String _dateKey(DateTime date) =>
      '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  // 解析本機儲存的任務完成紀錄。
  List<WellnessRecord> _decodeRecords(String? raw) {
    if (raw == null || raw.isEmpty) return [];
    try {
      final decoded = jsonDecode(raw);
      return decoded is List
          ? decoded
                .whereType<Map>()
                .map(
                  (item) =>
                      WellnessRecord.fromJson(item.cast<String, dynamic>()),
                )
                .toList()
          : [];
    } on FormatException {
      return [];
    }
  }

  // 依每日完成紀錄重算連續天數。
  void _recalculateStreak() {
    final days = records.map((record) => record.dateKey).toSet();
    var date = DateTime.now();
    var count = 0;
    while (days.contains(_dateKey(date))) {
      count++;
      date = date.subtract(const Duration(days: 1));
    }
    streak = count;
  }

  // 將花園進度與完成紀錄儲存到本機。
  Future<void> _persist() async {
    final prefs = await SharedPreferences.getInstance();
    await prefs.setInt(_key('points'), points);
    await prefs.setInt(_key('streak'), streak);
    await prefs.setString(_key('activeTaskId'), activeTaskId ?? '');
    await prefs.setString(_key('latestFeedback'), latestFeedback ?? '');
    await prefs.setString(
      _key('records'),
      jsonEncode(records.map((record) => record.toJson()).toList()),
    );
  }
}
