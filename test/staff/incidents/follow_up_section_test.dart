import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/staff/incidents/follow_up_section.dart';

import '../../support/fake_backend.dart';

Future<void> pump(WidgetTester tester, FakeBackend backend, {bool open = true}) async {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: SingleChildScrollView(
          child: FollowUpSection(api: backend.client(), incidentId: 2, residentId: 9103, open: open),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

FakeBackend stub({bool canCreate = true}) => FakeBackend()
  ..on('GET', '/me/permissions', 200, [
    if (canCreate) {'function': 'TASK_CHECKLIST', 'operation': 'CREATE'},
  ])
  ..on('GET', '/incidents/2/follow-up-tasks', 200, [])
  ..on('GET', '/task-types', 200, [
    {'id': 5, 'name': 'Đo sinh hiệu', 'status': 'ACTIVE'},
  ])
  ..on('GET', '/staff', 200, [])
  ..on('POST', '/care-tasks/ad-hoc', 201, {});

void main() {
  testWidgets('FR_045b_giaoViecTiepTheo_guiLenhViecPhatSinhTheoSuCo', (tester) async {
    final backend = stub();
    await pump(tester, backend);
    await tester.tap(find.text('Giao việc tiếp theo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu việc tiếp theo'));
    await tester.pumpAndSettle();
    expect(find.text('Chọn loại công việc'), findsOneWidget);
    expect(backend.calls('POST', '/care-tasks/ad-hoc'), isEmpty);

    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đo sinh hiệu').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Việc cần làm'), 'Đo lại huyết áp');
    await tester.tap(find.text('Lưu việc tiếp theo'));
    await tester.pumpAndSettle();

    final body = jsonDecode(backend.calls('POST', '/care-tasks/ad-hoc').single.body) as Map<String, dynamic>;
    expect(body['residentId'], 9103);
    expect(body['taskTypeId'], 5);
    expect(body['basis'], {'type': 'INCIDENT_FOLLOW_UP', 'id': 2});
    expect(body['content'], 'Đo lại huyết áp');
    expect(body['importance'], 'MANDATORY');
    expect(body['shared'], true);
    expect(DateTime.parse(body['plannedAt'] as String).isAfter(DateTime.now()), isTrue);
  });

  testWidgets('FR_045b_khongCoQuyenLapViec_khongHienNut', (tester) async {
    await pump(tester, stub(canCreate: false));
    expect(find.text('Giao việc tiếp theo'), findsNothing);
  });

  testWidgets('FR_045b_suCoDaDong_khongHienNut', (tester) async {
    await pump(tester, stub(), open: false);
    expect(find.text('Giao việc tiếp theo'), findsNothing);
  });
}
