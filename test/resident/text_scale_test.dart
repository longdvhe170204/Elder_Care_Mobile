import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';
import 'package:mobile/common/auth/secure_store.dart';
import 'package:mobile/common/auth/session_controller.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/resident/sos/sos_button.dart';

import '../support/fake_backend.dart';

// USA-02 (NFR-05): màn của người cao tuổi ở cỡ chữ 200% trên máy 360 x 780 không tràn, nút chính cuộn tới được.

void useLargeText(WidgetTester tester) {
  tester.view.devicePixelRatio = 1;
  tester.view.physicalSize = const Size(360, 780);
  tester.platformDispatcher.textScaleFactorTestValue = 2;
  addTearDown(tester.view.reset);
  addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
}

Future<void> scrollAndTap(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text));
  await tester.pumpAndSettle();
  await tester.tap(find.text(text));
  await tester.pumpAndSettle();
}

void main() {
  late FakeBackend backend;
  late MemoryStore store;

  setUp(() {
    backend = FakeBackend()
      ..on('POST', '/auth/qr-login', 200, loginResponse())
      ..on('GET', '/me', 200, residentUser());
    store = MemoryStore();
    store.values[sosIntroSeenKey] = 'seen';
    store.values[SessionController.deviceTokenKey] = 'device-token-1';
  });

  Future<void> pumpApp(WidgetTester tester, FakeBiometric biometric) async {
    final s = session(backend, store, biometric);
    await s.start();
    await tester.pumpWidget(
      ElderCareApp(
        session: s,
        queue: memoryQueue(s),
        scannerBuilder: (onCode) => Center(
          child: ElevatedButton(onPressed: () => onCode('qr-123'), child: const Text('Giả quét mã')),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('USA_02_manQuetMaVaHoiSinhTrac_chu200_khongTran', (tester) async {
    useLargeText(tester);
    await pumpApp(tester, FakeBiometric());
    await openResidentLogin(tester);
    expect(tester.takeException(), isNull);

    await scrollAndTap(tester, 'Giả quét mã');
    expect(find.text('Mở bằng vân tay hoặc khuôn mặt?'), findsOneWidget);
    expect(tester.takeException(), isNull);
    await scrollAndTap(tester, 'Để sau');
    expect(find.textContaining('Hôm nay'), findsWidgets);
  });

  testWidgets('USA_02_manKhoa_chu200_khongTran_moKhoaDuoc', (tester) async {
    useLargeText(tester);
    store.values[SessionController.tokenKey] = 'session-1';
    store.values[SessionController.biometricKey] = 'on';
    await pumpApp(tester, FakeBiometric());
    expect(find.text('Ứng dụng đang khóa'), findsOneWidget);
    expect(tester.takeException(), isNull);

    await scrollAndTap(tester, 'Mở bằng vân tay hoặc khuôn mặt');
    expect(find.textContaining('Hôm nay'), findsWidgets);
  });

  testWidgets('USA_02_manGioiThieuSos_chu200_khongTran_daHieuDuoc', (tester) async {
    useLargeText(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.resident(Brightness.light),
        home: SosIntroGate(store: MemoryStore(), child: const Text('Đã vào app')),
      ),
    );
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);

    await scrollAndTap(tester, 'Đã hiểu');
    expect(find.text('Đã vào app'), findsOneWidget);
  });
}
