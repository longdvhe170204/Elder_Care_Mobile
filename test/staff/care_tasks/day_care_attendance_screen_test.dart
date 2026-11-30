import 'dart:async';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/api/api_client.dart';
import 'package:mobile/staff/care_tasks/day_care_attendance_gateway.dart';
import 'package:mobile/staff/care_tasks/day_care_attendance_screen.dart';

class FixtureAttendance implements DayCareAttendanceGateway {
  Future<DayCareAttendanceData> Function(String)? loader;
  bool writable = true, fail = false;
  final keys = <String>[];
  int? leftId, pickupId, correctedId, checkedInId;
  String? correctedAt, correctedReason;
  List<Map<String, dynamic>> pickups = [];
  @override
  Future<DayCareAttendanceData> load(String date) async => loader != null
      ? loader!(date)
      : DayCareAttendanceData(
          rows: [
            {
              'id': 5,
              'residentId': 77,
              'status': 'PRESENT',
              'adHocSession': true,
              'arrivedAt': '2026-11-01T01:00:00Z',
              'arrivalRecordId': 41,
            },
          ],
          residents: [
            {'id': 77, 'fullName': '[Người kiểm thử]'},
            {'id': 79, 'fullName': '[Người bán trú khác]'},
          ],
          canCreate: writable,
        );

  @override
  Future<List<Map<String, dynamic>>> pickupRecords(int residentId) async => pickups;

  @override
  Future<void> checkIn(int resident, String key) async {
    keys.add(key);
    checkedInId = resident;
    if (fail) throw ApiProblem(409, 'ATTENDANCE_STATE_CONFLICT', 'Không thể điểm danh.');
  }

  @override
  Future<void> checkOut(int id, int pickup, String key) async {
    leftId = id;
    pickupId = pickup;
  }

  @override
  Future<void> correct(int id, String at, String reason, String key) async {
    correctedId = id;
    correctedAt = at;
    correctedReason = reason;
  }
}

void main() {
  Future<void> show(WidgetTester t, FixtureAttendance gateway, {Future<void> Function()? onOpenPickups}) async {
    await t.pumpWidget(
      MaterialApp(
        home: Scaffold(
          body: DayCareAttendanceScreen(gateway: gateway, date: '2026-11-01', onOpenPickups: onOpenPickups),
        ),
      ),
    );
    await t.pumpAndSettle();
  }

  testWidgets('FR_012_hienCoMatVaPhatSinhKhongTuGuiLenh', (t) async {
    final g = FixtureAttendance();
    await show(t, g);
    expect(find.text('Có mặt'), findsOneWidget);
    expect(find.text('Buổi phát sinh'), findsOneWidget);
    expect(g.keys, isEmpty);
  });
  testWidgets('FR_049_chiXemKhongHienNutDiemDanh', (t) async {
    final g = FixtureAttendance()..writable = false;
    await show(t, g);
    expect(find.text('Có mặt'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Điểm danh đến'), findsNothing);
    expect(find.text('Điểm danh về'), findsNothing);
    expect(find.text('Đính chính giờ đến'), findsNothing);
  });
  testWidgets('FR_012_doiNgayKhongHienLaiTrangThaiCuKhiTaiHoacLoi', (t) async {
    final g = FixtureAttendance();
    await show(t, g);
    final pending = Completer<DayCareAttendanceData>();
    g.loader = (_) => pending.future;
    await t.enterText(find.widgetWithText(TextField, 'Ngày xem trạng thái (dd/MM/yyyy)'), '02/11/2026');
    await t.tap(find.text('Xem trạng thái'));
    await t.pump();
    expect(find.text('Có mặt'), findsNothing);
    pending.completeError(ApiProblem(403, 'PERMISSION_DENIED', 'Bạn không có quyền xem điểm danh.'));
    await t.pumpAndSettle();
    expect(find.text('Có mặt'), findsNothing);
    expect(find.text('Bạn không có quyền xem điểm danh.'), findsOneWidget);
    expect(find.widgetWithText(FilledButton, 'Điểm danh đến'), findsNothing);
  });
  testWidgets('BR_M04_02_loiGiuNguoiDaChonVaKhoaThuLai', (t) async {
    final g = FixtureAttendance()..fail = true;
    await show(t, g);
    await t.tap(find.byKey(const Key('attendance-resident')));
    await t.pumpAndSettle();
    // Người 77 đang Có mặt nên không có trong danh sách chọn
    expect(find.text('[Người kiểm thử]'), findsOneWidget);
    await t.tap(find.text('[Người bán trú khác]').last);
    await t.pumpAndSettle();
    await t.tap(find.widgetWithText(FilledButton, 'Điểm danh đến'));
    await t.pumpAndSettle();
    expect(find.text('Không thể điểm danh.'), findsOneWidget);
    await t.tap(find.widgetWithText(FilledButton, 'Điểm danh đến'));
    await t.pumpAndSettle();
    expect(g.keys, hasLength(2));
    expect(g.keys[0], g.keys[1]);
    expect(g.checkedInId, 79);
  });
  testWidgets('BR_M04_02_diemDanhVeChonBanGhiDonChuaDungThayChoNhapMa', (t) async {
    final g = FixtureAttendance()
      ..pickups = [
        {'id': 90, 'type': 'SELF_RETURN', 'status': 'UNUSED', 'at': '2026-11-01T09:00:00Z'},
        {'id': 91, 'type': 'DAY_CARE_DEPARTURE', 'status': 'USED', 'at': '2026-11-01T08:00:00Z'},
        {'id': 92, 'type': 'TEMPORARY_ABSENCE', 'status': 'UNUSED', 'at': '2026-11-01T08:00:00Z'},
      ];
    await show(t, g);
    await t.tap(find.byKey(const Key('attendance-leave-5')));
    await t.pumpAndSettle();
    expect(find.text('Tự về'), findsOneWidget);
    expect(find.byType(RadioListTile<int>), findsOneWidget);
    expect(find.text('Ghi lúc 01/11/2026 16:00'), findsOneWidget);
    await t.tap(find.text('Xác nhận điểm danh về'));
    await t.pumpAndSettle();
    expect(g.leftId, 5);
    expect(g.pickupId, 90);
  });
  testWidgets('BR_M04_02_chuaCoBanGhiDonThiMoQuyTrinhDonRoiTaiLai', (t) async {
    final g = FixtureAttendance();
    var opened = 0;
    await show(
      t,
      g,
      onOpenPickups: () async {
        opened++;
        g.pickups = [
          {'id': 93, 'type': 'DAY_CARE_DEPARTURE', 'status': 'UNUSED', 'at': '2026-11-01T09:30:00Z'},
        ];
      },
    );
    await t.tap(find.byKey(const Key('attendance-leave-5')));
    await t.pumpAndSettle();
    expect(find.text('Chưa có bản ghi đón nào còn dùng được.'), findsOneWidget);
    expect(t.widget<FilledButton>(find.widgetWithText(FilledButton, 'Xác nhận điểm danh về')).onPressed, isNull);
    await t.tap(find.text('Ghi đón mới'));
    await t.pumpAndSettle();
    expect(opened, 1);
    expect(find.text('Bán trú về'), findsOneWidget);
    await t.tap(find.text('Xác nhận điểm danh về'));
    await t.pumpAndSettle();
    expect(g.pickupId, 93);
  });
  testWidgets('FR_015_dinhChinhGioDenDungBanGhiCuaDong', (t) async {
    final g = FixtureAttendance();
    await show(t, g);
    expect(find.text('Đính chính giờ về'), findsNothing);
    await t.tap(find.text('Đính chính giờ đến'));
    await t.pumpAndSettle();
    // Điền sẵn giờ đã ghi theo giờ Việt Nam
    expect(find.widgetWithText(TextField, '01/11/2026 08:00'), findsOneWidget);
    await t.enterText(find.widgetWithText(TextField, 'Thời điểm đúng (dd/MM/yyyy HH:mm)'), '01/11/2026 07:45');
    await t.enterText(find.widgetWithText(TextField, 'Lý do đính chính'), 'Ghi nhầm giờ');
    await t.tap(find.text('Gửi đính chính giờ'));
    await t.pumpAndSettle();
    expect(g.correctedId, 41);
    expect(g.correctedAt, '2026-11-01T07:45:00+07:00');
    expect(g.correctedReason, 'Ghi nhầm giờ');
  });
}
