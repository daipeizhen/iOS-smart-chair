/// 健康花園中的每日伸展任務。
class WellnessTask {
  const WellnessTask({
    required this.id,
    required this.title,
    required this.description,
    required this.postureCode,
    required this.durationSeconds,
    required this.points,
    this.exerciseId,
    this.videoUri,
  });

  final String id;
  final String title;
  final String description;
  final String postureCode;
  final int durationSeconds;
  final int points;
  final int? exerciseId;
  final Uri? videoUri;

  /// 優先使用影片網址，無效時再嘗試 YouTube 欄位，只接受完整的 HTTP(S) 網址。
  static Uri? parseVideoUri(Map<String, dynamic> exercise) {
    for (final key in ['video_url', 'youtube_url']) {
      final uri = Uri.tryParse(exercise[key]?.toString().trim() ?? '');
      if (uri != null &&
          (uri.scheme == 'https' || uri.scheme == 'http') &&
          uri.host.isNotEmpty) {
        return uri;
      }
    }
    return null;
  }
}

/// 任務完成紀錄，供連續天數與歷史清單使用。
class WellnessRecord {
  const WellnessRecord({
    required this.taskId,
    required this.dateKey,
    required this.completedAt,
    required this.feedback,
    required this.points,
  });

  final String taskId;
  final String dateKey;
  final DateTime completedAt;
  final String feedback;
  final int points;

  /// 將完成紀錄轉成可儲存的欄位。
  Map<String, dynamic> toJson() => {
    'taskId': taskId,
    'dateKey': dateKey,
    'completedAt': completedAt.toIso8601String(),
    'feedback': feedback,
    'points': points,
  };

  /// 將本機儲存的欄位還原成任務完成紀錄。
  factory WellnessRecord.fromJson(Map<String, dynamic> json) => WellnessRecord(
    taskId: json['taskId']?.toString() ?? '',
    dateKey: json['dateKey']?.toString() ?? '',
    completedAt:
        DateTime.tryParse(json['completedAt']?.toString() ?? '') ??
        DateTime.now(),
    feedback: json['feedback']?.toString() ?? '',
    points: int.tryParse(json['points']?.toString() ?? '') ?? 0,
  );
}
