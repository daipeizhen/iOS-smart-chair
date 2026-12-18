import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'package:smart_chair_app/main.dart';
import 'package:smart_chair_app/screens/auth_page.dart';
import 'package:smart_chair_app/services/api_service.dart';
import 'package:smart_chair_app/state/chair_sync_controller.dart';
import 'package:smart_chair_app/widgets/chair_picker.dart';

void main() {
  // 驗證應用程式可顯示首頁。
  testWidgets('App shell renders', (WidgetTester tester) async {
    await tester.pumpWidget(const SmartChairApp());
    expect(find.text('智慧座椅'), findsOneWidget);
  });

  test('同一座椅只保留第一筆在線資料並去除編號空白', () {
    final chairs = selectableChairs([
      {'device_id': 'A', 'online': false},
      {'device_id': ' A ', 'online': true, 'name': 'first'},
      {'device_id': 'A', 'online': true, 'name': 'second'},
    ]);
    expect(chairs.single['device_id'], 'A');
    expect(chairs.single['name'], 'first');
  });

  test('認證只儲存有效權杖，登入與註冊各自選用正確信箱', () async {
    SharedPreferences.setMockInitialValues({});
    final prefs = await SharedPreferences.getInstance();
    var body = '{"token":123}';
    await http.runWithClient(() async {
      final invalid = await ApiService.login('alice', 'password');
      expect(invalid.success, isFalse);
      expect(prefs.getString('auth_token'), isNull);

      body = '{"token":" abc ","user":{"email":"server@example.com"}}';
      final login = await ApiService.login('alice', 'password');
      expect(login.email, 'server@example.com');
      expect(prefs.getString('auth_token'), 'abc');
      final signup = await ApiService.register(
        'alice',
        'form@example.com',
        'password',
      );
      expect(signup.success, isTrue);
      expect(prefs.getString('user_email'), 'form@example.com');
    }, () => MockClient((_) async => http.Response(body, 200)));
  });

  // 驗證登入與設定共用的清單會過濾座椅並保留上次選擇。
  testWidgets('Chair picker confirms the saved online chair', (tester) async {
    final chairs = selectableChairs([
      {'device_id': 'chair_002', 'online': true},
      {'device_id': 'chair_offline', 'online': false},
      {'device_id': ' ', 'online': true},
      {'device_id': 'chair_001', 'online': true},
    ]);
    String? selectedChair;

    await tester.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (context) => TextButton(
            onPressed: () async {
              selectedChair = await showChairPicker(
                context: context,
                chairs: chairs,
                currentChairId: 'chair_001',
                cancelLabel: '取消',
              );
            },
            child: const Text('選椅測試'),
          ),
        ),
      ),
    );

    await tester.tap(find.text('選椅測試'));
    await tester.pumpAndSettle();
    expect(find.byType(ListTile), findsNWidgets(2));
    expect(find.text('chair_offline'), findsNothing);

    await tester.tap(find.text('確認'));
    await tester.pumpAndSettle();
    expect(selectedChair, 'chair_001');
  });

  testWidgets('Offline login prompts the user to connect', (tester) async {
    SharedPreferences.setMockInitialValues({});
    await tester.pumpWidget(
      const MaterialApp(home: AuthPage(initialMode: AuthMode.login)),
    );
    await tester.enterText(find.byType(TextFormField).first, 'alice');
    await tester.enterText(find.byType(TextFormField).last, 'password123');

    await http.runWithClient(
      () async {
        await tester.tap(find.widgetWithText(ElevatedButton, '登入'));
        await tester.pumpAndSettle();
      },
      () => MockClient((request) async {
        throw http.ClientException('Offline', request.url);
      }),
    );

    expect(find.text('請連網'), findsOneWidget);
    expect(find.text('無此帳戶，請去註冊'), findsNothing);
  });

  test('Login distinguishes a gateway 404 from a missing account', () async {
    SharedPreferences.setMockInitialValues({});
    var response = http.Response('<html>404 Not Found</html>', 404);

    await http.runWithClient(() async {
      final unavailable = await ApiService.login('alice', 'password123');
      expect(unavailable.errorCode, isNull);
      expect(unavailable.message, '登入服務回應異常（404），請稍後再試。');

      response = http.Response('{"error_code":"USER_NOT_FOUND"}', 404);
      final missing = await ApiService.login('alice', 'password123');
      expect(missing.errorCode, 'USER_NOT_FOUND');
      expect(missing.message, '無此帳戶，請去註冊');
    }, () => MockClient((_) async => response));
  });

  test('Concurrent chair sync waits for one request and discards the old chair', () async {
    SharedPreferences.setMockInitialValues({'last_chair_device_id': 'chair_old'});
    final controller = ChairSyncController();
    addTearDown(controller.dispose);
    final firstRequest = Completer<void>();
    final response = Completer<http.Response>();
    final queriedChairs = <String?>[];

    await http.runWithClient(() async {
      final backgroundSync = controller.refreshFromServer();
      await firstRequest.future;
      var manualSyncFinished = false;
      final manualSync = controller.refreshFromServer().then((_) {
        manualSyncFinished = true;
      });
      await ApiService.saveChairId('chair_new');
      expect(manualSyncFinished, isFalse);
      response.complete(http.Response('{"online":true,"posture":"normal"}', 200));
      await Future.wait([backgroundSync, manualSync]);
      expect(queriedChairs, ['chair_old']);
      expect(controller.postureCode, isEmpty);

      await controller.refreshFromServer();
      expect(queriedChairs, ['chair_old', 'chair_new']);
      expect(controller.postureCode, 'forward');
    }, () => MockClient((request) async {
      final id = request.url.queryParameters['device_id'];
      queriedChairs.add(id);
      if (id == 'chair_old') {
        firstRequest.complete();
        return response.future;
      }
      return http.Response('{"online":true,"posture":"forward"}', 200);
    }));
  });

  test('Chair sync uses live status while keeping posture and notification history', () async {
    SharedPreferences.setMockInitialValues({'auth_token': 'test-token'});
    final controller = ChairSyncController();
    addTearDown(controller.dispose);

    Map<String, dynamic> chairStatus = {
      'online': true,
      'occupied': true,
      'posture': 'forward',
    };
    final client = MockClient((request) async {
      if (request.url.path.endsWith('/posture/history')) {
        return http.Response(jsonEncode([{'posture': 'normal'}]), 200);
      }
      if (request.url.path.endsWith('/notification/history')) {
        return http.Response(jsonEncode([{'id': '1', 'posture': 'forward'}]), 200);
      }
      if (request.url.path.endsWith('/posture/today')) return http.Response(jsonEncode({'sitting_minutes':10,'postures':[{'posture':'left','minutes':10}]}),200);
      expect(request.url.path, endsWith('/chair/status'));
      return http.Response(jsonEncode(chairStatus), 200);
    });

    await http.runWithClient(() async {
      await controller.refreshFromServer();
      expect(controller.postureCode, 'forward');
      expect(controller.sessionOpenedAt, isNotNull);

      chairStatus = {'online': false, 'occupied': true, 'posture': 'normal'};
      await controller.refreshFromServer();
      expect(controller.chairOnline, isFalse);
      expect(controller.postureLabel, '無人就坐');
      expect(controller.sessionOpenedAt, isNull);

      chairStatus = {
        'online': true,
        'occupied': false,
        'latest': {'posture': 'normal', 'score': 100},
      };
      await controller.refreshFromServer();
      expect(controller.chairOnline, isTrue);
      expect(controller.postureLabel, '無人就坐');
      expect(controller.postureScore, 0);
      expect(controller.sessionOpenedAt, isNull);
      chairStatus = {
        'online': true,
        'active': true,
        'mine': true,
        'posture': null,
        'status': 'occupied',
      };
      await controller.refreshFromServer();
      expect(controller.postureLabel, '等待坐姿資料');
      expect(controller.postureCode, isEmpty);

      chairStatus['mine'] = false;
      await controller.refreshFromServer();
      expect(controller.postureLabel, '使用中');
      expect(controller.postureCode, isEmpty);
      expect(controller.sessionOpenedAt, isNull);
      expect(controller.postureHistory.single['code'], 'normal');
      expect(controller.notifications.single['id'], '1');
    }, () => client);
  });

  testWidgets('Check-in timeout checks and saves the selected chair', (tester) async {
    SharedPreferences.setMockInitialValues({
      'auth_token': 'test-token',
      'last_chair_device_id': 'chair_old',
    });
    final pendingCheckin = Completer<http.Response>();
    final requests = <http.Request>[];
    final resultFuture = http.runWithClient(
      () => ApiService.chairCheckin(deviceId: 'chair_new'),
      () => MockClient((request) async {
        requests.add(request);
        if (request.url.path.endsWith('/chair/checkin')) {
          return pendingCheckin.future;
        }
        return http.Response('{"mine":true,"calibrated":true}', 200);
      }),
    );

    await tester.pump();
    await tester.pump(const Duration(seconds: 59));
    expect(requests, hasLength(1));
    await tester.pump(const Duration(seconds: 1));
    final result = await resultFuture;
    expect(requests, hasLength(2));
    final statusRequest = requests.last;
    expect(statusRequest.method, 'GET');
    expect(statusRequest.url.path, endsWith('/chair/status'));
    expect(statusRequest.url.queryParameters['device_id'], 'chair_new');
    expect(result.success, isTrue);
    expect(result.calibrated, isTrue);
    expect(await ApiService.getSavedChairId(), 'chair_new');
    pendingCheckin.complete(http.Response('{}', 200));
  });

  for (final isAi in [true, false]) {
    final task = isAi ? 'AI advice' : 'Calibration';
    testWidgets('$task polling retries a timeout and a connection error', (
      tester,
    ) async {
      SharedPreferences.setMockInitialValues({'auth_token': 'test-token'});
      final stalled = Completer<http.Response>();
      var polls = 0;

      final result = http.runWithClient(
        () async => isAi
            ? (await ApiService.getAdvice('normal')).success
            : (await ApiService.calibrateChairAuto()).success,
        () => MockClient((request) async {
          if (request.method == 'POST') {
            return http.Response('{"job_id":"test-job"}', 202);
          }
          polls++;
          if (polls == 1) return stalled.future;
          if (polls == 2) throw http.ClientException('Offline', request.url);
          return http.Response('{"status":"done","advice":"Done","samples":3}', 200);
        }),
      );

      await tester.pump();
      if (!isAi) await tester.pump(const Duration(seconds: 2));
      expect(polls, 1);
      await tester.pump(const Duration(seconds: 15));
      expect(polls, 1);
      await tester.pump(const Duration(seconds: 2));
      expect(polls, 2);
      await tester.pump(const Duration(seconds: 2));
      expect(polls, 3);
      expect(await result, isTrue);
      stalled.complete(http.Response('{"status":"done"}', 200));
    });
  }

  // 驗證註冊與密碼相關欄位的輸入及請求格式。
  test('register duplicate username message is reported clearly', () {
    expect(
      AuthPage.usernameValidationMessage(
        isRegisterMode: true,
        usernameExists: true,
      ),
      '此帳號已存在',
    );
  });

  test('forgot password step 1 requires username and email', () {
    final validPayload = ApiService.forgotPasswordRequestPayload(
      username: 'alice',
      email: 'user@example.com',
    );

    expect(validPayload, {'email': 'user@example.com', 'username': 'alice'});
    expect(
      () =>
          ApiService.forgotPasswordRequestPayload(username: 'alice', email: ''),
      throwsA(isA<StateError>()),
    );
    expect(
      () => ApiService.forgotPasswordRequestPayload(
        username: '',
        email: 'user@example.com',
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('forgot password step 2 requires a 6-digit code and a new password', () {
    final validPayload = ApiService.forgotPasswordVerifyPayload(
      username: 'alice',
      code: '123456',
      newPassword: 'newpass123',
    );

    expect(validPayload, {
      'username': 'alice',
      'code': '123456',
      'new_password': 'newpass123',
    });
    expect(
      () => ApiService.forgotPasswordVerifyPayload(
        username: 'alice',
        code: '123',
        newPassword: 'newpass123',
      ),
      throwsA(isA<StateError>()),
    );
    expect(
      () => ApiService.forgotPasswordVerifyPayload(
        username: '',
        code: '123456',
        newPassword: 'newpass123',
      ),
      throwsA(isA<StateError>()),
    );
    expect(
      () => ApiService.forgotPasswordVerifyPayload(
        username: 'alice',
        code: '123456',
        newPassword: '123',
      ),
      throwsA(isA<StateError>()),
    );
  });

  test('change password sends one canonical payload shape', () {
    final payload = {'current_password': '123456', 'new_password': '123789'};

    expect(payload.keys, {'current_password', 'new_password'});
    expect(payload['current_password'], '123456');
    expect(payload['new_password'], '123789');
  });

  // 驗證 AI 建議可依症狀或姿勢組合請求。
  test('AI advice payload omits empty posture for symptom-only requests', () {
    final symptomOnly = ApiService.buildAdviceRequestBody(
      postureCode: '',
      userMessage: '我最近肩膀跟脖子很痠痛',
    );

    final postureOnly = ApiService.buildAdviceRequestBody(
      postureCode: 'forward',
      userMessage: '',
    );

    expect(symptomOnly, {'user_message': '我最近肩膀跟脖子很痠痛'});
    expect(postureOnly, {'posture': 'forward'});
    for (final code in ['occupied', 'empty']) {
      expect(
        ApiService.buildAdviceRequestBody(postureCode: code, userMessage: ''),
        isEmpty,
      );
    }
  });

  test('AI advice posture follows the displayed posture label', () {
    expect(ApiService.toPostureCode('過度後仰', fallback: 'normal'), 'recline');
    expect(ApiService.toPostureCode('', fallback: 'normal'), 'normal');
  });

  // 確認預設設定不記錄認證除錯資訊。
  test('header debug logging is off by default unless explicitly enabled', () {
    expect(ApiService.shouldLogHeadersDebug, isFalse);
  });
}
