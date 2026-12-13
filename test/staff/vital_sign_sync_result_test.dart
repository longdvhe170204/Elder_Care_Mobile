import 'dart:convert';

import 'package:drift/drift.dart' show driftRuntimeOptions;
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/offline/offline_database.dart';
import 'package:mobile/common/offline/offline_queue.dart';
import 'package:mobile/common/offline/record_types.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/staff/vital_signs/vital_signs_dialog.dart';

import '../support/fake_backend.dart';

// 007 T018 (UC-32, FR-010 → FR-016, BR-M15-20): ghi, đo lại, lịch sử và ghi khi mất mạng trên app nhân viên.
void main() {
  late FakeBackend backend;
  late OfflineQueue queue;
  late OfflineDatabase database;

  const catalog = [
    {
      'id': 1,
      'name': 'Huyết áp',
      'unit': 'mmHg',
      'active': true,
      'components': [
        {'code': 'SYSTOLIC', 'name': 'Tâm thu'},
        {'code': 'DIASTOLIC', 'name': 'Tâm trương'},
      ],
    },
  ];

  Map<String, dynamic> record({int id = 10, String status = 'CONFIRMED', String level = 'WARNING', int? taskId}) => {
    'id': id,
    'indicatorId': 1,
    'taskId': taskId,
    'values': {'SYSTOLIC': 150, 'DIASTOLIC': 95},
    'measuredAt': '2026-12-12T01:30:00Z',
    'measuredBy': 'Trần Thu Hà',
    'level': level,
    'confirmationStatus': status,
    'labels': <String>[],
  };

  setUp(() {
    driftRuntimeOptions.dontWarnAboutMultipleDatabases = true;
    backend = FakeBackend();
    database = OfflineDatabase(NativeDatabase.memory());
    queue = OfflineQueue(database, backend.client());
    backend.on('GET', '/vital-sign-catalog', 200, catalog);
    backend.on('GET', '/residents/7/vital-signs', 200, [record()]);
  });
  tearDown(() => database.close());

  Future<void> open(WidgetTester tester, {bool canRecord = true}) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: VitalSignsPanel(api: backend.client(), residentId: 7, queue: queue, accountId: 3, canRecord: canRecord),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder finder) async {
    await tester.ensureVisible(finder);
    await tester.tap(finder);
    await tester.pumpAndSettle();
  }

  Future<void> fill(WidgetTester tester) async {
    await tap(tester, find.text('Ghi chỉ số'));
    await tap(tester, find.byKey(const ValueKey('vital.indicator')));
    await tap(tester, find.text('Huyết áp').last);
    await tester.enterText(find.byKey(const ValueKey('vital.SYSTOLIC')), '120');
    await tester.enterText(find.byKey(const ValueKey('vital.DIASTOLIC')), '80');
  }

  testWidgets('US1_lichSuHienGiaTriMucVaNguoiDo', (tester) async {
    await open(tester);
    expect(find.text('Huyết áp: 150/95 mmHg'), findsOneWidget);
    expect(find.textContaining('Vượt ngưỡng'), findsOneWidget);
    expect(find.textContaining('Trần Thu Hà'), findsOneWidget);
  });

  testWidgets('FR_080_chiXemThiKhongCoNutGhi', (tester) async {
    await open(tester, canRecord: false);
    expect(find.text('Ghi chỉ số'), findsNothing);
  });

  testWidgets('US1_ghiTrucTuyen_guiGiaTriTheoThanhPhan', (tester) async {
    backend.on('POST', '/residents/7/vital-signs', 201, record(id: 11, level: 'NORMAL'));
    await open(tester);
    await fill(tester);
    await tap(tester, find.text('Lưu chỉ số'));
    expect(jsonDecode(backend.calls('POST', '/residents/7/vital-signs').single.body), {
      'indicatorId': 1,
      'values': {'SYSTOLIC': 120, 'DIASTOLIC': 80},
      'immediateAction': false,
    });
    expect(find.textContaining('Đã lưu chỉ số'), findsOneWidget);
    expect(await queue.unsynced(3), isEmpty);
  });

  testWidgets('FR_015_giaTriNguyHiem_yeuCauDoLai', (tester) async {
    backend.on(
      'POST',
      '/residents/7/vital-signs',
      201,
      record(id: 12, status: 'AWAITING_REMEASUREMENT', level: 'DANGEROUS'),
    );
    backend.on('POST', '/vital-sign-records/12/remeasure', 201, record(id: 13, level: 'NORMAL'));
    await open(tester);
    await fill(tester);
    await tap(tester, find.text('Lưu chỉ số'));
    expect(find.textContaining('Cần đo lại Huyết áp'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('vital.SYSTOLIC')), '130');
    await tester.enterText(find.byKey(const ValueKey('vital.DIASTOLIC')), '85');
    await tap(tester, find.text('Lưu kết quả đo lại'));
    expect(backend.calls('POST', '/vital-sign-records/12/remeasure'), hasLength(1));
  });

  testWidgets('BR_M15_20_matMang_vaoHangDoiVaKetQuaDongBoBiTuChoi', (tester) async {
    await open(tester);
    await fill(tester);
    backend.down = true;
    await tap(tester, find.text('Lưu chỉ số'));
    expect(find.textContaining('Chưa đồng bộ'), findsOneWidget);
    final waiting = (await queue.unsynced(3)).single;
    expect(waiting.recordType, 'M06.BAN_GHI_CHI_SO');
    expect(jsonDecode(waiting.content), {
      'residentId': 7,
      'indicatorId': 1,
      'values': {'SYSTOLIC': 120, 'DIASTOLIC': 80},
      'immediateAction': false,
    });
    expect(recordTypeLabel(waiting.recordType), 'Chỉ số sinh tồn');

    backend.down = false;
    backend.on('POST', '/sync', 200, {
      'results': [
        {'idempotencyKey': waiting.idempotencyKey, 'result': 'REJECTED', 'reason': 'Ngoài phạm vi phân công'},
      ],
    });
    final report = await queue.sync(3);
    expect(report.results.single.reason, 'Ngoài phạm vi phân công');
  });

  testWidgets('BR_M06_04_doLaiTuChecklist_timBanGhiCuaCongViec', (tester) async {
    backend.on('GET', '/residents/7/vital-signs', 200, [
      record(id: 5, status: 'AWAITING_REMEASUREMENT', taskId: 8),
      record(id: 6, status: 'AWAITING_REMEASUREMENT', taskId: 9),
    ]);
    backend.on('POST', '/vital-sign-records/6/remeasure', 201, record(id: 7, level: 'NORMAL'));
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: TaskRemeasurePanel(api: backend.client(), residentId: 7, taskId: 9, onSaved: () {}),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('vital.SYSTOLIC')), '130');
    await tester.enterText(find.byKey(const ValueKey('vital.DIASTOLIC')), '85');
    await tap(tester, find.text('Lưu kết quả đo lại'));
    expect(backend.calls('POST', '/vital-sign-records/6/remeasure'), hasLength(1));
  });
}
