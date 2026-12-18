import 'package:shared_preferences/shared_preferences.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:smart_chair_app/models/wellness_models.dart';
import 'package:smart_chair_app/screens/health_garden_page.dart';
import 'package:smart_chair_app/state/wellness_controller.dart';
import 'package:smart_chair_app/widgets/stretch_video_button.dart';

// 固定測試資料，避免畫面測試依賴後端每日計畫。
class _Garden extends WellnessController {
  bool get listening => hasListeners;

  @override
  List<WellnessTask> get tasks => [
    for (var i = 1; i <= 3; i++)
      WellnessTask(
        id: '$i',
        exerciseId: i,
        title: '動作 $i',
        description: '伸展',
        postureCode: '$i',
        durationSeconds: 30,
        points: 10,
        videoUri: Uri.parse('https://youtu.be/$i'),
      ),
  ];

  @override
  bool isCompletedToday(String taskId) => taskId == '2';
}

void main() {
  testWidgets('花園切換控制器及離開頁面時解除舊監聽', (tester) async {
    final first = _Garden();
    final second = _Garden();
    Widget garden(_Garden controller) => MaterialApp(
      home: HealthGardenPage(controller: controller, postureCode: 'normal'),
    );
    await tester.pumpWidget(garden(first));
    expect(first.listening, isTrue);
    await tester.pumpWidget(garden(second));
    expect(first.listening, isFalse);
    expect(second.listening, isTrue);
    await tester.pumpWidget(const SizedBox());
    expect(second.listening, isFalse);
    first.dispose();
    second.dispose();
  });

  test('優先讀取 video_url，無效時改讀 youtube_url', () {
    const fallback = 'https://youtu.be/second';
    for (final value in [null, ' ', 'invalid', 'file:///tmp/video']) {
      expect(
        WellnessTask.parseVideoUri({
          'video_url': value,
          'youtube_url': fallback,
        }),
        Uri.parse(fallback),
      );
    }
    expect(
      WellnessTask.parseVideoUri({
        'video_url': ' https://youtu.be/first ',
        'youtube_url': fallback,
      }),
      Uri.parse('https://youtu.be/first'),
    );
    expect(WellnessTask.parseVideoUri({}), isNull);
  });

  testWidgets('三張任務卡含推薦和已完成任務都保留對應影片', (tester) async {
    await tester.binding.setSurfaceSize(const Size(390, 1400));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: HealthGardenPage(controller: _Garden(), postureCode: '1'),
        ),
      ),
    );
    expect(find.text('AI 今日介入'), findsOneWidget);
    expect(find.byIcon(Icons.check_circle_rounded), findsOneWidget);
    expect(find.text('觀看伸展影片'), findsNWidgets(4));
    expect(
      tester
          .widgetList<StretchVideoButton>(find.byType(StretchVideoButton))
          .map((button) => button.uri.path),
      ['/1', '/1', '/2', '/3'],
    );
    await tester.tap(find.byTooltip('完成任務').first);
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('完成後身體感受如何？'), findsOneWidget);
  });

  testWidgets('推薦任務接受後可立即回饋，不需等待 30 秒', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.binding.setSurfaceSize(const Size(375, 812));
    addTearDown(() => tester.binding.setSurfaceSize(null));
    await tester.pumpWidget(
      MaterialApp(
        home: HealthGardenPage(controller: _Garden(), postureCode: '1'),
      ),
    );
    await tester.tap(find.text('接受建議，加入今日任務'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));
    await tester.tap(find.text('完成伸展並回饋'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('更放鬆'), findsOneWidget);
  });
}
