import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/auth/secure_store.dart';
import 'package:mobile/common/auth/session_controller.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/family/family_root.dart';

import '../support/fake_backend.dart';
import 'portal/portal_screen_test.dart' show resident;

// Khung người thân cùng bố cục app nhân viên (Figma "Trang chủ nhân viên · Điều hướng ba tab"): thanh dưới cố định 3 tab
// cho mọi người thân, kể cả khi thiếu quyền; người thân của nhiều người cao tuổi chọn người ở đầu Trang chủ.

const _tabs = ['Trang chủ', 'Thông báo', 'Tài khoản'];

Future<FakeBackend> _pump(WidgetTester tester, List<Map<String, dynamic>> residents) async {
  final store = MemoryStore();
  await store.write(SessionController.tokenKey, 'family-1');
  final backend = FakeBackend()
    ..on('GET', '/me', 200, user('FAMILY_MEMBER'))
    ..on('GET', '/family-portal/residents', 200, residents)
    ..on('GET', '/family-portal/residents/5/general', 200, {'status': 'IN_RESIDENCE', 'location': 'Phòng 101'})
    ..on('GET', '/family-portal/residents/6/general', 200, {'status': 'TEMPORARILY_ABSENT'})
    ..on('GET', '/me/notifications', 200, {'items': <Object>[]});
  final s = session(backend, store, FakeBiometric(available: false));
  await s.start();
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: FamilyRoot(session: s),
    ),
  );
  await tester.pumpAndSettle();
  return backend;
}

List<String> _labels(WidgetTester tester) => [
  for (final d in tester.widgetList<NavigationDestination>(find.byType(NavigationDestination))) d.label,
];

void main() {
  testWidgets('nguoiThan_luonDu3Tab', (tester) async {
    await _pump(tester, [resident()]);
    expect(_labels(tester), _tabs);
  });

  testWidgets('khongCoNguoiCaoTuoi_van3Tab_baoChuaCo', (tester) async {
    await _pump(tester, []);
    expect(_labels(tester), _tabs);
    expect(find.text('Chưa có người cao tuổi nào có quan hệ Hiệu lực với tài khoản này.'), findsOneWidget);
  });

  testWidgets('trangChu_dauManCoTenNguoiDung_taiKhoanCoDangXuat', (tester) async {
    await _pump(tester, [resident()]);
    expect(find.text('Người thân'), findsOneWidget);
    await tester.tap(find.widgetWithText(NavigationDestination, 'Tài khoản'));
    await tester.pumpAndSettle();
    expect(find.text('Đổi mật khẩu'), findsOneWidget);
    expect(find.text('Đăng xuất'), findsOneWidget);
  });

  testWidgets('motNguoiCaoTuoi_khongCoOChon', (tester) async {
    await _pump(tester, [resident()]);
    expect(find.byType(ChoiceChip), findsNothing);
  });

  testWidgets('haiNguoiCaoTuoi_coOChon', (tester) async {
    await _pump(tester, [
      resident(),
      {...resident(), 'residentId': 6, 'fullName': 'Trần Văn Bình'},
    ]);
    expect(find.byType(ChoiceChip), findsNWidgets(2));
    expect(find.text('Phòng 101'), findsOneWidget);
    await tester.tap(find.widgetWithText(ChoiceChip, 'Trần Văn Bình'));
    await tester.pumpAndSettle();
    expect(find.text('Tạm vắng'), findsOneWidget);
    expect(find.text('Phòng 101'), findsNothing);
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Trần Văn Bình')).selected, isTrue);
    expect(tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, 'Nguyễn Thị Lan')).selected, isFalse);
  });
}
