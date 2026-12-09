import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/staff/medication/dose_sheet.dart';
import 'package:mobile/staff/medication/medication_round_repository.dart';
import 'package:mobile/staff/medication/medication_round_screen.dart';

import 'medication_fixtures.dart';

// BF-07 dễ dùng hơn (audit 2026-12-04): liều thuốc gia đình gửi chưa có lô thì báo trước và khóa Nhận thuốc (FR-044);
// Tạm giữ 1 liều ghi được khi chưa nhận thuốc (BF-07 bước 4); liều Bỏ lỡ ở nhóm Cần xem lại, không ở Đã xong; màn trống
// nói rõ lý do.

Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await tester.pumpAndSettle();
}

void main() {
  late RoundFixture f;

  setUp(() => f = RoundFixture());
  tearDown(() => f.cache.close());

  void tallScreen(WidgetTester tester) {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
  }

  Future<List<Map<String, dynamic>>> items(WidgetTester tester, List<Map<String, dynamic>> doses) async {
    serveRound(f.backend);
    f.backend.on('GET', '/medication-doses/rounds', 200, doses);
    final MedicationRoundLoad load = (await tester.runAsync(() => f.repository.load(7)))!;
    return load.round.items;
  }

  Future<void> pumpSheet(WidgetTester tester, List<Map<String, dynamic>> items) async {
    tallScreen(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: DoseSheet(
            accountId: 7,
            items: items,
            repository: f.repository,
            newKey: () => 'k',
            clock: () => DateTime.utc(2026, 11, 5, 1, 5),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Map<String, dynamic> familyDue({required List<Map<String, dynamic>> lots}) => {
    ...dose('10-202611050800', prescriptionId: 10, status: 'DUE', scheduled: '2026-11-05T01:00:00Z'),
    'medicationSource': 'FAMILY_SENT',
    'usableBatches': lots,
  };

  testWidgets('FR_044_giaDinhGuiChuaCoLo_baoTruoc_khoaNhanThuoc', (tester) async {
    await pumpSheet(tester, await items(tester, [familyDue(lots: [])]));

    expect(find.textContaining('Chưa có thuốc gia đình gửi dùng được cho liều này'), findsOneWidget);
    final button = tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Nhận thuốc'));
    expect(button.onPressed, isNull);
    expect(find.text('Không thực hiện'), findsOneWidget);
  });

  testWidgets('FR_044_giaDinhGuiCoLo_nhanThuocBinhThuong', (tester) async {
    await pumpSheet(
      tester,
      await items(tester, [
        familyDue(
          lots: [
            {'batchId': 2, 'expiryDate': '2027-12-31'},
          ],
        ),
      ]),
    );

    expect(find.textContaining('Chưa có thuốc gia đình gửi'), findsNothing);
    final button = tester.widget<OutlinedButton>(find.widgetWithText(OutlinedButton, 'Nhận thuốc'));
    expect(button.onPressed, isNotNull);
  });

  testWidgets('BF07_buoc4_tamGiu1Lieu_khongCanNhanThuoc_batBuocLyDo', (tester) async {
    f.backend.on('POST', '/medication-doses/10-202611050800/hold', 200, {});
    await pumpSheet(
      tester,
      await items(tester, [
        dose('10-202611050800', prescriptionId: 10, status: 'DUE', scheduled: '2026-11-05T01:00:00Z'),
      ]),
    );

    await tester.tap(find.text('Tạm giữ 1 liều'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu kết quả'));
    await tester.pumpAndSettle();
    expect(find.text('Nhập lý do tạm giữ 1 liều.'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Lý do (bắt buộc)'), 'Huyết áp 85 mmHg');
    await tester.tap(find.text('Lưu kết quả'));
    await settle(tester);

    final call = f.backend.calls('POST', '/medication-doses/10-202611050800/hold').single;
    expect(jsonDecode(call.body), {'reason': 'Huyết áp 85 mmHg'});
  });

  Future<void> pumpRound(WidgetTester tester) async {
    tallScreen(tester);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: MedicationRoundScreen(repository: f.repository, accountId: 7, newKey: () => 'k'),
      ),
    );
    await settle(tester);
  }

  testWidgets('BoLo_oNhomCanXemLai_khongODaXong', (tester) async {
    serveRound(f.backend);
    f.backend.on('GET', '/medication-doses/rounds', 200, [
      {
        ...dose('10-202611050800', prescriptionId: 10, status: 'MISSED', scheduled: '2026-11-05T01:00:00Z'),
        'result': {'id': 5},
      },
    ]);
    await pumpRound(tester);

    expect(find.text('Phát thuốc'), findsOneWidget);
    expect(find.text('Cần xem lại (1)'), findsOneWidget);
    expect(find.text('Đã xong'), findsNothing);
    expect(find.text('Ghi đã dùng muộn'), findsOneWidget);
  });

  testWidgets('manTrong_noiRoLyDo', (tester) async {
    serveRound(f.backend);
    f.backend.on('GET', '/medication-doses/rounds', 200, []);
    await pumpRound(tester);

    expect(find.text('Chưa có liều nào cần phát lúc này.'), findsOneWidget);
    expect(find.textContaining('chưa được phân công người cao tuổi nào'), findsOneWidget);
  });

  testWidgets('Q514_Q512_chiSoKhongBatBuoc_hienNguongCuaDon', (tester) async {
    serveRound(f.backend);
    f.backend.on('GET', '/prescriptions/10', 200, {
      'id': 10,
      'medicationId': 20,
      'dosage': 1,
      'route': 'đường uống',
      'requiredMeasurements': ['BODY_TEMPERATURE'],
      'measurementConditions': [
        {'metric': 'BODY_TEMPERATURE', 'minValue': 38.5, 'holdInstruction': 'Không dùng, báo Bác sĩ'},
      ],
    });
    f.backend.on('POST', '/medication-doses/10-202611050800/administer', 200, {});
    final MedicationRoundLoad load = (await tester.runAsync(() => f.repository.load(7)))!;
    final due = load.round.items.where((i) => (i['dose'] as Map)['doseKey'] == '10-202611050800').toList();
    await pumpSheet(tester, due);

    await tester.tap(find.text('Đã dùng'));
    await tester.pumpAndSettle();
    expect(find.text('Nhiệt độ trước khi dùng (°C)'), findsOneWidget);
    expect(find.text('Ngưỡng của đơn: Nhiệt độ từ 38,5 °C. Ngoài ngưỡng: Không dùng, báo Bác sĩ'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Nhiệt độ trước khi dùng (°C)'), 'cao');
    await tester.tap(find.text('Lưu kết quả'));
    await tester.pumpAndSettle();
    expect(find.text('Chỉ số Nhiệt độ phải là số.'), findsOneWidget);

    await tester.enterText(find.widgetWithText(TextField, 'Nhiệt độ trước khi dùng (°C)'), '');
    await tester.tap(find.text('Lưu kết quả'));
    await settle(tester);
    final call = f.backend.calls('POST', '/medication-doses/10-202611050800/administer').single;
    expect((jsonDecode(call.body) as Map).containsKey('measurements'), isFalse);
  });
}
