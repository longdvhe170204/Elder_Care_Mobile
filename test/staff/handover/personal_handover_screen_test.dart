import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/staff/handover/personal_handover_screen.dart';

import '../../support/fake_backend.dart';

// Q-467: bàn giao việc còn lại giữa ca; một nút giao, người nhận bấm Nhận một lần lấy cả gói, lỗi hiện điều kiện thiếu.

Future<void> pumpScreen(WidgetTester tester, FakeBackend backend) async {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(body: PersonalHandoverScreen(api: backend.client())),
    ),
  );
  await tester.pumpAndSettle();
}

Map<String, dynamic> bundle({required bool mine}) => {
  'key': '9005-1-1700000000000',
  'fromStaffId': 9005,
  'fromName': 'Hoàng Thị Dung',
  'shiftId': 1,
  'floorAreaId': 9001,
  'givenAt': '2026-11-30T07:10:00Z',
  'mine': mine,
  'status': mine ? 'PENDING_APPROVAL' : 'APPROVED',
  'allowedCommands': [mine ? 'cancel' : 'receive'],
  'recipients': <Map<String, dynamic>>[],
  'items': [
    {'type': 'CARE_TASK', 'id': 11, 'title': 'Đo huyết áp', 'status': 'DUE'},
    {'type': 'INCIDENT', 'id': 1, 'title': 'Sự cố #1 · Ăn kém', 'status': 'MONITORING'},
  ],
};

void main() {
  late FakeBackend backend;
  setUp(() {
    backend = FakeBackend()
      ..on('GET', '/me/shifts', 200, [
        {
          'id': 1,
          'status': 'IN_PROGRESS',
          'allowedCommands': ['createPersonalHandover'],
        },
      ]);
  });

  testWidgets('Q_467_giao_guiLenh', (tester) async {
    backend
      ..on('GET', '/personal-handovers', 200, [])
      ..on('POST', '/shifts/1/personal-handover', 201, bundle(mine: true));
    await pumpScreen(tester, backend);
    await tester.tap(find.text('Bàn giao việc còn lại'));
    await tester.pumpAndSettle();
    expect(backend.calls('POST', '/shifts/1/personal-handover').single.headers['Idempotency-Key'], isNotEmpty);
    expect(find.text('Đã gửi đơn, chờ Trưởng tầng duyệt và chỉ định người nhận.'), findsOneWidget);
  });

  testWidgets('Q_467_nhan_guiLenh', (tester) async {
    backend
      ..on('GET', '/personal-handovers', 200, [bundle(mine: false)])
      ..on('POST', '/personal-handovers/9005-1-1700000000000/receive', 200);
    await pumpScreen(tester, backend);
    expect(find.text('Hoàng Thị Dung bàn giao 2 việc'), findsOneWidget);
    expect(find.text('• Sự cố #1 · Ăn kém'), findsOneWidget);
    await tester.tap(find.text('Nhận 2 việc'));
    await tester.pumpAndSettle();
    expect(backend.calls('POST', '/personal-handovers/9005-1-1700000000000/receive'), hasLength(1));
    expect(find.text('Đã nhận 2 việc từ Hoàng Thị Dung.'), findsOneWidget);
  });

  testWidgets('Q_467_nhan_bi409_hienLyDo', (tester) async {
    backend
      ..on('GET', '/personal-handovers', 200, [bundle(mine: false)])
      ..on('POST', '/personal-handovers/9005-1-1700000000000/receive', 409, {
        'errorCode': 'CONDITION_NOT_MET',
        'detail': 'Điều kiện chưa thỏa',
        'unmetConditions': [
          {'code': 'Q-467', 'description': 'Người nhận phải cùng vai trò với người giao'},
        ],
      });
    await pumpScreen(tester, backend);
    await tester.tap(find.text('Nhận 2 việc'));
    await tester.pumpAndSettle();
    expect(find.text('Người nhận phải cùng vai trò với người giao'), findsOneWidget);
  });

  testWidgets('Q476_truongTangDuyet_vaKhongNhanTruocDuyet', (tester) async {
    final pending = {
      ...bundle(mine: false),
      'status': 'PENDING_APPROVAL',
      'allowedCommands': ['approve'],
      'recipients': [
        {'staffId': 9008, 'fullName': '[Điều dưỡng nhận]', 'role': 'NURSING_STAFF'},
      ],
    };
    backend
      ..on('GET', '/personal-handovers', 200, [pending])
      ..on('POST', '/personal-handovers/9005-1-1700000000000/approve', 200);
    await pumpScreen(tester, backend);
    expect(find.text('Nhận 2 việc'), findsNothing);
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('[Điều dưỡng nhận] · Điều dưỡng').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Duyệt và chỉ định'));
    await tester.pumpAndSettle();
    expect(backend.calls('POST', '/personal-handovers/9005-1-1700000000000/approve'), hasLength(1));
    expect(backend.calls('POST', '/personal-handovers/9005-1-1700000000000/receive'), isEmpty);
  });

  testWidgets('Q476_donChoDuyet_oManHep_vaChuLon_khongTran', (tester) async {
    backend.on('GET', '/personal-handovers', 200, [
      {
        ...bundle(mine: false),
        'status': 'PENDING_APPROVAL',
        'allowedCommands': ['approve'],
        'recipients': [
          {'staffId': 9008, 'fullName': '[Điều dưỡng nhận]', 'role': 'NURSING_STAFF'},
        ],
      },
    ]);
    await pumpScreen(tester, backend);
    tester.view.physicalSize = const Size(375, 900);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('Nhận 2 việc'), findsNothing);
  });

  testWidgets('Q_467_goiCuaToi_huy', (tester) async {
    backend
      ..on('GET', '/personal-handovers', 200, [bundle(mine: true)])
      ..on('DELETE', '/shifts/1/personal-handover', 204);
    await pumpScreen(tester, backend);
    expect(find.text('Chờ Trưởng tầng duyệt'), findsOneWidget);
    await tester.tap(find.text('Hủy bàn giao'));
    await tester.pumpAndSettle();
    expect(backend.calls('DELETE', '/shifts/1/personal-handover'), hasLength(1));
  });
}
