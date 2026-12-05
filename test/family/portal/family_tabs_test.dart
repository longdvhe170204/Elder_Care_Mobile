import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/auth/secure_store.dart';
import 'package:mobile/common/auth/session_controller.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/family/family_root.dart';

import '../../support/fake_backend.dart';
import 'portal_screen_test.dart' show resident;

// Lối vào trên Trang chủ người thân: Hôm nay (tình trạng, bữa ăn, sự cố phần chung, sức khỏe theo quyền có tác dụng),
// Lịch thăm, Chi phí; màn thiếu quyền nói rõ lý do, nhóm chỉ cho người đại diện ẩn với người khác.

String _today() {
  final vn = DateTime.now().toUtc().add(const Duration(hours: 7));
  return '${vn.year}-${vn.month.toString().padLeft(2, '0')}-${vn.day.toString().padLeft(2, '0')}';
}

Map<String, dynamic> _general({List<Object> menu = const []}) => {
  'residentId': 5,
  'fullName': 'Nguyễn Thị Lan',
  'status': 'IN_RESIDENCE',
  'location': 'Phòng 201, giường A',
  'visits': <Object>[],
  'absences': <Object>[],
  'dayCareSchedule': <Object>[],
  'incidents': <Object>[],
  'menu': menu,
  'unavailable': menu.isEmpty ? ['menu'] : <String>[],
};

Future<void> _pump(WidgetTester tester, Map<String, dynamic> r, {Map<String, dynamic>? general}) async {
  final store = MemoryStore();
  await store.write(SessionController.tokenKey, 'family-1');
  final backend = FakeBackend()
    ..on('GET', '/me', 200, user('FAMILY_MEMBER'))
    ..on('GET', '/family-portal/residents', 200, [r])
    ..on('GET', '/family-portal/residents/5/general', 200, general ?? _general());
  final s = session(backend, store, FakeBiometric(available: false));
  await s.start();
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: FamilyRoot(session: s),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> _openTab(WidgetTester tester, String label) async {
  final tile = find.text(label);
  await tester.scrollUntilVisible(tile, 200, scrollable: find.byType(Scrollable).first);
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('khongQuyenChiPhi_hienCauThieuQuyen', (tester) async {
    await _pump(tester, resident());
    await _openTab(tester, 'Chi phí');
    expect(find.textContaining('chưa được cấp quyền xem chi phí của Nguyễn Thị Lan'), findsOneWidget);
    expect(find.textContaining('Liên hệ người đại diện hoặc viện'), findsOneWidget);
    expect(find.text('Số dư'), findsNothing);
  });

  // Góp ý demo BF-16 (2026-12-03): người đại diện thiếu quyền không được bảo "liên hệ người đại diện"
  testWidgets('daiDien_khongQuyenChiPhi_chiBaoLienHeVien', (tester) async {
    await _pump(tester, resident(representative: true));
    await _openTab(tester, 'Chi phí');
    expect(find.textContaining('Liên hệ viện để được cấp.'), findsOneWidget);
    expect(find.textContaining('người đại diện hoặc viện'), findsNothing);
  });

  testWidgets('coQuyenChiPhi_hienSoDuVaBangChiPhi', (tester) async {
    await _pump(tester, resident(costs: true));
    await _openTab(tester, 'Chi phí');
    expect(find.text('Số dư'), findsOneWidget);
    expect(find.text('Bảng chi phí'), findsOneWidget);
  });

  testWidgets('daiDien_khongQuyenChiPhi_vanCoMuaHo', (tester) async {
    await _pump(tester, resident(representative: true));
    await _openTab(tester, 'Chi phí');
    expect(find.text('Đề nghị mua hộ'), findsOneWidget);
    // Góp ý demo BF-10 (2026-11-29): màn mở ra chỉ một thanh tiêu đề
    await tester.tap(find.text('Đề nghị mua hộ'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 500));
    expect(find.widgetWithText(AppBar, 'Đề nghị mua hộ'), findsOneWidget);
  });

  testWidgets('khongDaiDien_khongCoMucDaiDien', (tester) async {
    await _pump(tester, resident());
    for (final t in [
      'Việc của người đại diện',
      'Yêu cầu chờ xác nhận',
      'Yêu cầu thay đổi dịch vụ',
      'Hợp đồng',
      'Đồ gửi',
    ]) {
      expect(find.text(t, skipOffstage: false), findsNothing, reason: t);
    }
    for (final t in ['Hôm nay', 'Lịch thăm', 'Chi phí', 'Phản hồi', 'Hồ sơ']) {
      expect(find.text(t, skipOffstage: false), findsOneWidget, reason: t);
    }
  });

  testWidgets('daiDien_coMucDaiDien', (tester) async {
    await _pump(tester, resident(representative: true));
    for (final t in ['Yêu cầu chờ xác nhận', 'Yêu cầu thay đổi dịch vụ', 'Hợp đồng', 'Đồ gửi']) {
      expect(find.text(t, skipOffstage: false), findsOneWidget, reason: t);
    }
  });

  testWidgets('lichTham_khongQuyen_hienCauThieuQuyen', (tester) async {
    await _pump(tester, resident());
    await _openTab(tester, 'Lịch thăm');
    expect(find.textContaining('chưa được cấp quyền đăng ký thăm'), findsOneWidget);
    expect(find.text('Đăng ký thăm'), findsNothing);
  });

  testWidgets('homNay_hienThucDon', (tester) async {
    await _pump(
      tester,
      resident(),
      general: _general(
        menu: [
          {'date': _today(), 'mealName': 'Trưa', 'dishName': 'Cá kho'},
        ],
      ),
    );
    await _openTab(tester, 'Hôm nay');
    await tester.scrollUntilVisible(find.textContaining('Cá kho'), 200);
    expect(find.textContaining('Cá kho'), findsOneWidget);
  });

  testWidgets('homNay_khongQuyenSucKhoe_khongNut', (tester) async {
    await _pump(tester, resident());
    await _openTab(tester, 'Hôm nay');
    await tester.scrollUntilVisible(
      find.text('Thông tin sức khỏe chỉ hiện với người thân được người cao tuổi đồng ý chia sẻ.'),
      200,
    );
    expect(find.text('Xem sức khỏe'), findsNothing);
  });

  testWidgets('homNay_coQuyenSucKhoe_coNut', (tester) async {
    await _pump(tester, resident(health: true));
    await _openTab(tester, 'Hôm nay');
    await tester.scrollUntilVisible(find.text('Xem sức khỏe'), 200);
    expect(find.text('Xem sức khỏe'), findsOneWidget);
  });
}
