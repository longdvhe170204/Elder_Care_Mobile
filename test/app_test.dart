import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';
import 'package:mobile/common/auth/login_screen.dart';
import 'package:mobile/common/auth/secure_store.dart';
import 'package:mobile/common/auth/session_controller.dart';
import 'package:mobile/common/auth/session_guard.dart';
import 'package:mobile/resident/sos/sos_button.dart';

import 'support/fake_backend.dart';

// 000 T006, T007 (Q-346, Q-365): app chung mở đăng nhập rồi chuyển sang phần nhân viên, người thân hoặc người cao
// tuổi theo loại tài khoản của phiên.

Widget fakeScanner(void Function(String code) onCode) => const SizedBox.shrink();

Future<void> pumpSignedIn(WidgetTester tester, FakeBackend backend, MemoryStore store, String type) async {
  backend.on('GET', '/me', 200, user(type));
  store.values[SessionController.tokenKey] = 'session-1';
  final s = session(backend, store, FakeBiometric(available: false));
  await s.start();
  await tester.pumpWidget(ElderCareApp(session: s, queue: memoryQueue(s), scannerBuilder: fakeScanner));
  await tester.pumpAndSettle();
}

void main() {
  late FakeBackend backend;
  late MemoryStore store;

  setUp(() {
    backend = FakeBackend();
    store = MemoryStore();
    store.values[sosIntroSeenKey] = 'seen';
  });

  testWidgets('T006_taiKhoanNhanVien_vaoPhanNhanVien', (tester) async {
    await pumpSignedIn(tester, backend, store, 'STAFF');

    expect(find.byType(NavigationBar), findsOneWidget);
    expect(find.text('Hôm nay'), findsNothing);
  });

  testWidgets('T006_taiKhoanNguoiThan_vaoPhanNguoiThan', (tester) async {
    await pumpSignedIn(tester, backend, store, 'FAMILY_MEMBER');

    expect(find.byType(SessionGuard), findsOneWidget);
    expect(find.widgetWithText(NavigationDestination, 'Thông báo'), findsOneWidget);
  });

  testWidgets('T006_taiKhoanNguoiCaoTuoi_vaoHomNay', (tester) async {
    await pumpSignedIn(tester, backend, store, 'RESIDENT');

    expect(find.text('Hôm nay'), findsOneWidget);
    expect(find.byType(NavigationBar), findsNothing);
  });

  testWidgets('T006_chuaDangNhap_manDangNhapChung', (tester) async {
    final s = session(backend, store, FakeBiometric(available: false));
    await s.start();
    await tester.pumpWidget(ElderCareApp(session: s, queue: memoryQueue(s), scannerBuilder: fakeScanner));
    await tester.pumpAndSettle();

    expect(find.byKey(LoginScreen.usernameKey), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Đăng nhập'), findsOneWidget);
    expect(find.text('Quét mã QR cho người cao tuổi'), findsOneWidget);
    expect(find.text('Tôi là'), findsNothing);
  });

  testWidgets('FR_014a_mayDaGanNguoiCaoTuoi_vanCoManDangNhapChung', (tester) async {
    store.values[SessionController.deviceTokenKey] = 'device-token-1';
    final s = session(backend, store, FakeBiometric(available: false));
    await s.start();
    await tester.pumpWidget(ElderCareApp(session: s, queue: memoryQueue(s), scannerBuilder: fakeScanner));
    await tester.pumpAndSettle();

    expect(find.byKey(LoginScreen.usernameKey), findsOneWidget);
    expect(find.text('Quét mã QR cho người cao tuổi'), findsOneWidget);
    expect(find.byType(SosButton), findsOneWidget);
  });
}
