import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/staff/alerts/alerts_screen.dart';
import 'package:mobile/staff/beds/bed_readiness_screen.dart';
import 'package:mobile/staff/incidents/incidents_screen.dart';
import 'package:mobile/staff/my_work/my_work_section.dart';
import 'package:mobile/staff/notifications/call_reminder_screen.dart';

import '../../support/fake_backend.dart';

// Việc của tôi trên Trang chủ app nhân viên (000 FR-073 → FR-076, T122; chủ dự án duyệt 2026-11-29): khối đầu Trang chủ,
// tối đa 5 dòng và nút Xem tất cả; yêu cầu chờ duyệt mở màn duyệt của app; việc chỉ làm trên web ghi "Làm trên web".

Map<String, dynamic> _item(String flow, String type, int id, List<String> steps, {String? title}) => {
  'flow': flow,
  'subject': {'type': type, 'id': id},
  'residentId': null,
  'title': title ?? '$type $id',
  'steps': steps,
  'since': '2026-11-28T02:00:00Z',
};

void main() {
  late FakeBackend backend;
  late List<int> openedApprovals;

  setUp(() {
    backend = FakeBackend();
    openedApprovals = [];
  });

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: MyWorkSection(api: backend.client(), onOpenApproval: (id, code) async => openedApprovals.add(id)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('viecChoBan_duyetMoManDuyet_viecWebGhiLamTrenWeb', (tester) async {
    backend.on('GET', '/me/work-items', 200, {
      'total': 2,
      'items': [
        _item('APPROVAL', 'APPROVAL_REQUEST', 77, ['APPROVE'], title: 'YC-2026-000077'),
        _item('ADMISSION', 'ADMISSION_APPLICATION', 5, [
          'CONTRACT',
          'DEPOSIT',
        ], title: 'Đặng Văn Long · NCT-2026-009109'),
      ],
    });
    await pump(tester);

    expect(find.text('Việc của tôi (2)'), findsOneWidget);
    expect(find.text('Duyệt · chờ từ 28/11/2026'), findsOneWidget);
    expect(find.text('Lập hoặc sửa hợp đồng, Ghi thu tiền cọc · chờ từ 28/11/2026 · Làm trên web'), findsOneWidget);

    await tester.tap(find.text('YC-2026-000077'));
    await tester.pumpAndSettle();
    expect(openedApprovals, [77]);

    await tester.tap(find.text('Đặng Văn Long · NCT-2026-009109'));
    await tester.pumpAndSettle();
    expect(openedApprovals, [77]);
  });

  // Kiểm thử 2026-12-15: giường chờ sẵn sàng là việc của Trưởng tầng, xác nhận được ngay trên app
  testWidgets('giuongChoSanSang_moManXacNhanTrenApp', (tester) async {
    backend
      ..on('GET', '/me/work-items', 200, {
        'total': 1,
        'items': [
          _item('BED_READINESS', 'BED', 9107, ['CONFIRM_BED_READY'], title: 'Giường G1 · Phòng 301 · Tầng 3'),
        ],
      })
      ..on('GET', '/me/permissions', 200, [
        {'function': 'BED_READINESS', 'operation': 'CREATE'},
      ])
      ..on('GET', '/beds/9107/readiness-conditions', 200, {
        'allowed': true,
        'disinfectionRequired': false,
        'unmetConditions': [],
      });
    await pump(tester);

    expect(find.text('Xác nhận sẵn sàng · chờ từ 28/11/2026'), findsOneWidget);
    await tester.tap(find.text('Giường G1 · Phòng 301 · Tầng 3'));
    await tester.pumpAndSettle();
    expect(find.byType(BedReadinessScreen), findsOneWidget);
  });

  // Kiểm thử 2026-12-15: app có sẵn màn Cảnh báo, Sự cố nên mở thẳng, không ghi "Làm trên web"
  testWidgets('canhBaoSuCo_moManChiTietTrenApp', (tester) async {
    backend.on('GET', '/me/work-items', 200, {
      'total': 3,
      'items': [
        _item('CALL_REMINDER', 'CALL_REMINDER', 7, ['RECORD_CALL'], title: '3 lượt nhắc gọi điện chờ ghi kết quả'),
        _item('ALERT', 'ALERT', 2, ['RECEIVE_ALERT'], title: 'Trần Văn A · mức Khẩn cấp'),
        _item('INCIDENT', 'INCIDENT', 5, ['ASSIGN_INCIDENT'], title: 'Trần Văn B · mức Khẩn cấp'),
      ],
    });
    await pump(tester);
    expect(find.textContaining('Làm trên web'), findsNothing);

    await tester.tap(find.text('Trần Văn A · mức Khẩn cấp'));
    await tester.pumpAndSettle();
    expect(tester.widget<AlertDetailPage>(find.byType(AlertDetailPage)).alertId, 2);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text('Trần Văn B · mức Khẩn cấp'));
    await tester.pumpAndSettle();
    expect(tester.widget<IncidentDetailPage>(find.byType(IncidentDetailPage)).incidentId, 5);
    tester.state<NavigatorState>(find.byType(Navigator)).pop();
    await tester.pumpAndSettle();

    await tester.tap(find.text('3 lượt nhắc gọi điện chờ ghi kết quả'));
    await tester.pumpAndSettle();
    expect(tester.widget<CallReminderScreen>(find.byType(CallReminderScreen)).id, 7);
  });

  testWidgets('quaNamViec_hienNamDong_vaXemTatCa', (tester) async {
    backend.on('GET', '/me/work-items', 200, {
      'total': 6,
      'items': [
        for (var i = 1; i <= 6; i++) _item('SHIFT_SWAP', 'SHIFT_SWAP', i, ['ACCEPT_SWAP']),
      ],
    });
    await pump(tester);

    expect(find.textContaining('SHIFT_SWAP '), findsNWidgets(5));
    await tester.tap(find.text('Xem tất cả (6)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('SHIFT_SWAP '), findsNWidgets(6));
  });

  testWidgets('khongCoViecHoacLoi_khongHienKhoi', (tester) async {
    backend.on('GET', '/me/work-items', 200, {'total': 0, 'items': <Object>[]});
    await pump(tester);
    expect(find.textContaining('Việc của tôi'), findsNothing);

    backend = FakeBackend();
    await pump(tester);
    expect(find.textContaining('Việc của tôi'), findsNothing);
  });

  testWidgets('Q515_phieuDoiChieuThuoc_hienTenBuoc_lamTrenWeb', (tester) async {
    backend.on('GET', '/me/work-items', 200, {
      'total': 2,
      'items': [
        _item('MEDICATION_RECONCILIATION', 'MEDICATION_RECONCILIATION', 18, [
          'CONFIRM_RECONCILIATION',
        ], title: 'Phiếu 18'),
        _item('MEDICATION_RECONCILIATION', 'MEDICATION_RECONCILIATION', 19, [
          'REVISE_RECONCILIATION',
        ], title: 'Phiếu 19'),
      ],
    });
    await pump(tester);

    expect(find.text('Xác nhận phiếu đối chiếu · chờ từ 28/11/2026 · Làm trên web'), findsOneWidget);
    expect(find.text('Sửa và gửi lại phiếu · chờ từ 28/11/2026 · Làm trên web'), findsOneWidget);
  });
}
