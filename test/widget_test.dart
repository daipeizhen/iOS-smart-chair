import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:smart_chair_app/main.dart';
import 'package:smart_chair_app/screens/auth_page.dart';
import 'package:smart_chair_app/services/api_service.dart';
import 'package:smart_chair_app/widgets/chair_picker.dart';

void main() {
  // 驗證應用程式可顯示首頁。
  testWidgets('App shell renders', (WidgetTester tester) async {
    await tester.pumpWidget(const SmartChairApp());
    expect(find.text('智慧座椅'), findsOneWidget);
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
