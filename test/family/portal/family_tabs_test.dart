import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/auth/secure_store.dart';
import 'package:mobile/common/auth/session_controller.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/family/family_root.dart';

import '../../support/fake_backend.dart';
import 'portal_screen_test.dart' show resident;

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
    ..on('GET', '/family-portal/residents/5/daily-care-schedule', 200, {'items': []})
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
  await tester.pumpAndSettle();
  await tester.tap(tile);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('khongQuyenChiPhi_hienCauThieuQuyen', (tester) async {
    await _pump(tester, resident());
    await _openTab(tester, 'Chi phí');
    expect(find.textContaining('chưa được cấp quyền xem chi phí của Nguyễn Thị Lan'), findsOneWidget);
    expect(find.text('Số dư'), findsNothing);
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
    for (final t in ['Việc của người đại diện', 'Yêu cầu chờ xác nhận', 'Điều chỉnh hợp đồng', 'Hợp đồng', 'Đồ gửi']) {
      expect(find.text(t, skipOffstage: false), findsNothing, reason: t);
    }
    for (final t in ['Hôm nay', 'Lịch thăm', 'Chi phí', 'Phản hồi', 'Hồ sơ']) {
      expect(find.text(t, skipOffstage: false), findsOneWidget, reason: t);
    }
  });

  testWidgets('daiDien_coMucDaiDien', (tester) async {
    await _pump(tester, resident(representative: true));
    for (final t in ['Yêu cầu chờ xác nhận', 'Điều chỉnh hợp đồng', 'Hợp đồng', 'Đồ gửi']) {
      expect(find.text(t, skipOffstage: false), findsOneWidget, reason: t);
    }
  });

  testWidgets('lichTham_khongQuyen_hienCauThieuQuyen', (tester) async {
    await _pump(tester, resident());
    await _openTab(tester, 'Lịch thăm');
    expect(find.textContaining('chưa được cấp quyền đăng ký thăm'), findsOneWidget);
    expect(find.text('Đăng ký thăm'), findsNothing);
  });

  testWidgets('lichTham_coQuyen_coNutDangKy', (tester) async {
    await _pump(tester, resident(visits: true));
    await _openTab(tester, 'Lịch thăm');
    expect(find.text('Đăng ký thăm'), findsOneWidget);
  });

  testWidgets('FR_076_homNay_moThangLichChamSoc', (tester) async {
    await _pump(tester, resident(representative: true));
    expect(find.text('Đang lưu trú'), findsOneWidget);
    expect(find.text('Phòng 201, giường A'), findsOneWidget);
    await _openTab(tester, 'Hôm nay');
    expect(find.widgetWithText(AppBar, 'Lịch chăm sóc hằng ngày'), findsOneWidget);
    expect(find.text('Ngày này chưa có mục nào trong lịch.'), findsOneWidget);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(find.text('Theo dõi người thân'), findsOneWidget);
  });

  testWidgets('FR_046_buaAn_macDinhHomNay_vaChonNgayMai', (tester) async {
    final tomorrow = DateTime.parse(_today()).add(const Duration(days: 1));
    await _pump(
      tester,
      resident(),
      general: _general(
        menu: [
          {'date': tomorrow.toIso8601String().split('T').first, 'mealName': 'Trưa', 'dishName': 'Gà luộc'},
          {'date': _today(), 'mealName': 'Trưa', 'dishName': 'Cá kho'},
        ],
      ),
    );
    await _openTab(tester, 'Bữa ăn hôm nay');
    expect(find.text('Trưa'), findsOneWidget);
    expect(find.text('Cá kho'), findsOneWidget);
    expect(find.text('Gà luộc'), findsNothing);
    expect(find.text('Thực đơn'), findsOneWidget);
    expect(find.textContaining('Khi phục vụ'), findsNothing);
    if (tomorrow.weekday == DateTime.monday) {
      await tester.tap(find.byTooltip('Tuần sau'));
      await tester.pumpAndSettle();
    }
    await tester.tap(find.text(tomorrow.day.toString().padLeft(2, '0')));
    await tester.pumpAndSettle();
    expect(find.text('Gà luộc'), findsOneWidget);
    expect(find.text('Cá kho'), findsNothing);
  });

  testWidgets('FR_046_buaAn_chuaCoThucDon', (tester) async {
    await _pump(tester, resident());
    await _openTab(tester, 'Bữa ăn hôm nay');
    expect(find.text('Chưa có thực đơn công bố cho ngày này.'), findsOneWidget);
  });

  testWidgets('BR_M01_08_khongQuyenSucKhoe_baoLyDo', (tester) async {
    await _pump(tester, resident());
    await _openTab(tester, 'Sức khỏe');
    expect(find.textContaining('đồng ý chia sẻ'), findsOneWidget);
  });

  testWidgets('BR_M01_08_coQuyenSucKhoe_moTrucTiep', (tester) async {
    await _pump(tester, resident(health: true));
    await _openTab(tester, 'Sức khỏe');
    expect(find.textContaining('Giá trị hiện hành'), findsOneWidget);
  });
}
