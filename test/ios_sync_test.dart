import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:smart_chair_app/screens/home_page.dart';
import 'package:smart_chair_app/services/api_service.dart';
import 'package:smart_chair_app/state/chair_sync_controller.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(
    () => SharedPreferences.setMockInitialValues({
      'auth_token': 'test',
      'user_email': 'demo@example.invalid',
      'last_chair_device_id': 'A',
    }),
  );

  // 不操作真實座椅，模擬 iPhone 或 PWA 背景期間離線再恢復。
  testWidgets('回到前景立即同步，線上空值不可引用舊坐姿', (tester) async {
    final c = ChairSyncController();
    addTearDown(c.dispose);
    var online = false;
    final client = MockClient((request) async {
      final data = switch (request.url.path) {
        '/api/chair/checkin' => {'calibrated': true},
        '/api/chair/status' => {
          'online': online,
          'posture': null,
          'latest': {'posture': 'normal'},
        },
        '/api/posture/today' => {
          'sitting_minutes': 4,
          'postures': [
            {'posture': 'normal', 'minutes': 3, 'ratio': 0.75},
          ],
        },
        _ => [],
      };
      return http.Response(jsonEncode(data), 200);
    });
    await http.runWithClient(() async {
      await tester.pumpWidget(
        MaterialApp(home: HomePage(chairSyncController: c)),
      );
      await tester.pumpAndSettle();
      expect(c.offline, isTrue);
      expect(find.text('座椅離線'), findsOneWidget);
      expect(c.postureScore, 75);
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.paused);
      online = true;
      tester.binding.handleAppLifecycleStateChanged(AppLifecycleState.resumed);
      await tester.pump();
      await tester.pump();
      expect(c.chairOnline, isTrue);
      expect(c.postureCode, isEmpty);
      expect(find.text('等待坐姿資料'), findsOneWidget);
      await tester.pumpWidget(const SizedBox());
      c.stopAutoSync();
    }, () => client);
  });

  test('台灣午夜後的提醒依編號去重並排除週報', () async {
    final c = ChairSyncController()
      ..clock = () => DateTime.utc(2026, 12, 17, 16, 5);
    addTearDown(c.dispose);
    final client = MockClient(
      (r) async => http.Response(
        jsonEncode(
          r.url.path.endsWith('/notification/history')
              ? [
                  for (final id in [1, 1, 2, 3])
                    {
                      'id': id,
                      'kind': id == 2 ? 'weekly' : 'posture',
                      'timestamp': id == 3
                          ? '2026-12-17T15:59:59Z'
                          : '2026-12-17T16:00:00Z',
                    },
                ]
              : [],
        ),
        200,
      ),
    );
    await http.runWithClient(c.refreshFromServer, () => client);
    expect(c.notifications, hasLength(3));
    expect(c.todayReminderText, '1 次');
  });

  test('AI 查詢失敗再試沿用工作，完成後才重新提交', () async {
    var posts = 0;
    var gets = 0;
    final pending = AdviceJob();
    final client = MockClient((r) async {
      if (r.method == 'POST') {
        return http.Response(jsonEncode({'job_id': '${++posts}'}), 202);
      }
      expect(r.url.path, '/api/agent/jobs/$posts');
      if (++gets == 1) return http.Response('{}', 503);
      return http.Response('{"status":"done","advice":"ok"}', 200);
    });
    await http.runWithClient(() async {
      for (final expected in [false, true, true]) {
        expect(
          (await ApiService.getAdvice('left', pending: pending)).success,
          expected,
        );
      }
      expect(posts, 2);
      expect(gets, 3);
    }, () => client);
  });
}
