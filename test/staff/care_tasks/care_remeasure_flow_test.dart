import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/staff/care_tasks/care_checklist_cache.dart';
import 'package:mobile/staff/care_tasks/care_checklist_repository.dart';
import 'package:mobile/staff/care_tasks/care_checklist_screen.dart';
import 'package:mobile/staff/care_tasks/weekly_checklist.dart';

import '../../support/fake_backend.dart';
import 'care_checklist_cache_test.dart' show FixtureChecklistGateway;

// 005 FR-034, BR-M06-04: điều dưỡng phải thấy ngay công việc đo đang chờ đo lại.
void main() {
  late CareChecklistCache cache;
  late FixtureChecklistGateway gateway;
  late CareChecklistRepository repository;

  setUp(() {
    cache = CareChecklistCache(NativeDatabase.memory());
    gateway = FixtureChecklistGateway();
    repository = CareChecklistRepository(gateway, cache);
  });
  tearDown(() => cache.close());

  Map<String, dynamic> task({bool awaiting = false}) => {
    'id': 9,
    'taskType': 'Đo nhiệt độ',
    'status': 'DUE',
    'resultType': 'MEASURED_VALUE',
    'vitalSignType': 'BODY_TEMPERATURE',
    'residentId': 7,
    'residentCard': {'fullName': 'Người kiểm thử'},
    'plannedAt': '2026-12-13T01:00:00Z',
    'awaitingRemeasurementConfirmation': awaiting,
    'allowedCommands': awaiting ? <String>[] : ['record'],
  };

  testWidgets('BR_M06_04_dongTrongLichTuanHienChoDoLai', (tester) async {
    gateway.body['tasks'] = [task(awaiting: true)];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: WeeklyChecklist(
            shifts: (from, to) async => [
              {'id': 9, 'startsAt': '2026-12-13T00:00:00Z', 'endsAt': '2026-12-13T08:00:00Z', 'status': 'IN_PROGRESS'},
            ],
            repository: repository,
            accountId: 1,
            openTask: (shift, task) async {},
            clock: () => DateTime.utc(2026, 12, 13, 2),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Chờ đo lại'), findsOneWidget);
  });

  testWidgets('BR_M06_04_luuGiaTriNguyHiem_tuMoFormDoLai', (tester) async {
    final backend = FakeBackend();
    backend.on('GET', '/vital-sign-catalog', 200, [
      {
        'id': 2,
        'name': 'Nhiệt độ',
        'unit': '°C',
        'components': [
          {'code': 'VALUE', 'name': 'Giá trị'},
        ],
      },
    ]);
    backend.on('GET', '/residents/7/vital-signs', 200, [
      {
        'id': 6,
        'indicatorId': 2,
        'taskId': 9,
        'values': {'VALUE': 39.6},
        'confirmationStatus': 'AWAITING_REMEASUREMENT',
      },
    ]);
    gateway.body['tasks'] = [task()];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: CareChecklistScreen(repository: repository, accountId: 1, shiftId: 9, alertsApi: backend.client()),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('Đo nhiệt độ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ghi nhận kết quả'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('careResult.numeric')), '39.6');
    gateway.body['tasks'] = [task(awaiting: true)];
    await tester.ensureVisible(find.text('Lưu kết quả'));
    await tester.tap(find.text('Lưu kết quả'));
    await tester.pumpAndSettle();

    expect(gateway.recordings.single, {'numericValue': 39.6});
    expect(find.textContaining('Cần đo lại Nhiệt độ'), findsOneWidget);
  });
}
