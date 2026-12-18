import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_chair_app/services/api_service.dart';
import 'package:smart_chair_app/state/wellness_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(
    () => SharedPreferences.setMockInitialValues({'auth_token': 'test-token'}),
  );

  // 分別驗證有無 AI 建議時的每日伸展計畫。
  for (final hasAdvice in [false, true]) {
    test('優先使用三個每日任務並在重新載入後保留點數，近期有推薦 $hasAdvice', () async {
      var points = 0;
      final posts = <dynamic>[];
      await http.runWithClient(
        () async {
          final garden = WellnessController();
          await garden.initialize('user');
          expect(garden.tasks.map((task) => task.exerciseId), [11, 12, 13]);
          expect(await garden.completeTask(garden.tasks.first), isTrue);
          expect(posts, [11]);
          expect(garden.points, 15);
          final reloaded = WellnessController();
          await reloaded.initialize('user');
          expect(reloaded.points, 15);
          expect(reloaded.isCompletedToday('11'), isTrue);
        },
        () => MockClient((request) async {
          switch (request.url.pathSegments.last) {
            case 'stretch-plan':
              return http.Response(
                jsonEncode({
                  'recommended_exercises': [
                    if (hasAdvice) {'id': 99},
                  ],
                  'tasks': [
                    for (final id in [11, 12, 13]) {'id': id},
                  ],
                }),
                200,
              );
            case 'complete':
              expect(request.method, 'POST');
              posts.add(jsonDecode(request.body)['exercise_id']);
              points = 15;
              return http.Response('{"garden":{"points":15}}', 201);
            case 'garden':
              return http.Response(jsonEncode({'points': points}), 200);
            case 'history':
              return http.Response('[]', 200);
            default:
              fail('Unexpected request ${request.url}');
          }
        }),
      );
    });
  }

  test('略過空陣列及非清單欄位，舊版回應最多顯示三項', () async {
    final tasks = await http.runWithClient(
      ApiService.getStretchPlan,
      () => MockClient(
        (_) async => http.Response(
          '{"tasks":[],"recommended_exercises":[],"exercises":{},"data":[{"id":1},{"id":2},{"id":3},{"id":4}]}',
          200,
        ),
      ),
    );
    expect(tasks.map((task) => task['id']), [1, 2, 3]);
  });

  test('內建任務缺少動作編號時不加分也不寫入紀錄', () async {
    final garden = WellnessController();
    expect(await garden.completeTask(garden.tasks.first), isFalse);
    expect(garden.points, 0);
    expect(garden.records, isEmpty);
  });
}
