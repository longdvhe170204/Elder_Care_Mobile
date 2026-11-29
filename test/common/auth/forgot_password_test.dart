import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/common/api/api_client.dart';
import 'package:mobile/common/auth/forgot_password_screen.dart';
import 'package:mobile/common/auth/login_screen.dart';
import 'package:mobile/common/theme/app_theme.dart';

/// 002 T105 (US3 #12, #13; FR-052a, Q-06; api-002 /auth/password-reset/*): "Quên mật khẩu" trên app chung chỉ hiện khi
/// kênh tin nhắn đã cấu hình; ba bước số điện thoại → mã (máy chủ kiểm) → mật khẩu mới; mã sai hiện câu của máy chủ, ở lại
/// bước nhập mã.
void main() {
  ApiClient backend(bool available, List<http.Request> sent, {int verifyStatus = 204}) => ApiClient(
    baseUrl: 'http://api',
    httpClient: MockClient((request) async {
      sent.add(request);
      return switch (request.url.path) {
        '/api/v1/auth/password-reset/availability' => http.Response(
          jsonEncode({'available': available}),
          200,
          headers: {'content-type': 'application/json'},
        ),
        '/api/v1/auth/password-reset/request' => http.Response('', 202),
        '/api/v1/auth/password-reset/verify' when verifyStatus == 204 => http.Response('', 204),
        '/api/v1/auth/password-reset/confirm' => http.Response('', 204),
        _ => http.Response.bytes(
          utf8.encode(
            jsonEncode({
              'status': verifyStatus,
              'errorCode': 'RESET_CODE_INVALID',
              'detail': 'Mã không đúng, đã hết hạn hoặc không còn hiệu lực',
            }),
          ),
          verifyStatus,
          headers: {'content-type': 'application/problem+json; charset=utf-8'},
        ),
      };
    }),
  );

  Future<void> open(WidgetTester tester, ApiClient api) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: LoginScreen(onSubmit: (_, _) async {}, residentLogin: (_) => const SizedBox(), api: api),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> enterCode(WidgetTester tester, String code) async {
    await tester.enterText(find.byKey(ForgotPasswordScreen.codeKey), code);
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
  }

  Future<void> fillPassword(WidgetTester tester) async {
    await tester.enterText(find.byKey(ForgotPasswordScreen.newPasswordKey), 'moi12345');
    await tester.enterText(find.byKey(ForgotPasswordScreen.againKey), 'moi12345');
    await tester.ensureVisible(find.text('Đặt mật khẩu mới').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đặt mật khẩu mới').last);
    await tester.pumpAndSettle();
  }

  testWidgets('Q_06_chuaCauHinh_anQuenMatKhau', (tester) async {
    await open(tester, backend(false, []));
    expect(find.text('Quên mật khẩu?'), findsNothing);
  });

  testWidgets('FR_052a_xinMa_datMatKhauMoi_quayVeDangNhap', (tester) async {
    final sent = <http.Request>[];
    await open(tester, backend(true, sent));

    await tester.tap(find.text('Quên mật khẩu?'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(ForgotPasswordScreen.phoneKey), ' 0912 000 111 ');
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    expect(find.text('Nhập mã OTP đã được gửi về số điện thoại để hoàn tất đặt lại mật khẩu'), findsOneWidget);
    expect(find.byKey(ForgotPasswordScreen.newPasswordKey), findsNothing);
    await enterCode(tester, '123456');
    expect(find.byKey(ForgotPasswordScreen.codeKey), findsNothing);
    await fillPassword(tester);

    expect(find.text('Đã đặt mật khẩu mới. Đăng nhập bằng mật khẩu mới.'), findsOneWidget);
    final bodies = sent.where((r) => r.method == 'POST').map((r) => jsonDecode(r.body)).toList();
    expect(bodies, [
      {'phoneNumber': '0912 000 111'},
      {'phoneNumber': '0912 000 111', 'code': '123456'},
      {'phoneNumber': '0912 000 111', 'code': '123456', 'newPassword': 'moi12345'},
    ]);
  });

  testWidgets('FR_052a_maSai_hienCauMayChu_giuManNhapMa', (tester) async {
    final sent = <http.Request>[];
    await open(tester, backend(true, sent, verifyStatus: 422));

    await tester.tap(find.text('Quên mật khẩu?'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(ForgotPasswordScreen.phoneKey), '0912000111');
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    await enterCode(tester, '000000');

    expect(find.text('Mã không đúng, đã hết hạn hoặc không còn hiệu lực'), findsOneWidget);
    expect(find.byKey(ForgotPasswordScreen.codeKey), findsOneWidget);
    expect(find.byKey(ForgotPasswordScreen.newPasswordKey), findsNothing);
    expect(sent.where((r) => r.url.path.endsWith('/confirm')), isEmpty);
  });

  testWidgets('FR_052a_soSaiDinhDang_baoLoi_khongGoiMayChu', (tester) async {
    final sent = <http.Request>[];
    await open(tester, backend(true, sent));

    await tester.tap(find.text('Quên mật khẩu?'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(ForgotPasswordScreen.phoneKey), '11');
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();

    expect(find.text('Số điện thoại chưa đúng, ví dụ 0912 345 678'), findsOneWidget);
    expect(find.byKey(ForgotPasswordScreen.codeKey), findsNothing);
    expect(sent.where((r) => r.method == 'POST'), isEmpty);
  });

  test('FR_052a_isPhoneNumber_diDong10So_coDinh11So_dau84', () {
    for (final ok in ['0912345678', '0912 345 678', '+84 912-345-678', '84912345678', '(028) 3822.1234']) {
      expect(isPhoneNumber(ok), isTrue, reason: ok);
    }
    for (final bad in ['11', '091234567', '912345678', '0912abc678', '091234567890']) {
      expect(isPhoneNumber(bad), isFalse, reason: bad);
    }
  });

  testWidgets('FR_052a_matKhauMoi_nutConMat_hienAnTungO', (tester) async {
    await open(tester, backend(true, []));

    await tester.tap(find.text('Quên mật khẩu?'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(ForgotPasswordScreen.phoneKey), '0912000111');
    await tester.tap(find.text('Xác nhận'));
    await tester.pumpAndSettle();
    await enterCode(tester, '123456');

    bool hidden(Key key) => tester.widget<TextField>(find.byKey(key)).obscureText;
    expect(hidden(ForgotPasswordScreen.newPasswordKey), isTrue);
    expect(hidden(ForgotPasswordScreen.againKey), isTrue);
    expect(find.byTooltip('Hiện mật khẩu'), findsNWidgets(2));

    await tester.tap(find.byTooltip('Hiện mật khẩu').first);
    await tester.pump();
    expect(hidden(ForgotPasswordScreen.newPasswordKey), isFalse);
    expect(hidden(ForgotPasswordScreen.againKey), isTrue);
    expect(find.byTooltip('Ẩn mật khẩu'), findsOneWidget);
  });
}
