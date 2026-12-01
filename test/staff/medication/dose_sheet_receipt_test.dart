import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/staff/medication/dose_sheet.dart';
import 'package:mobile/staff/medication/medication_round_repository.dart';

import 'medication_fixtures.dart';

// Q-463 (BR-M07-26): Nhận thuốc bắt buộc trước khi cho uống. Chưa nhận thì chỉ ghi được Không thực hiện, Hoãn; người
// khác nhận thì không ghi được; người nhận Trả lại được khi chưa có kết quả, bắt buộc lý do.

Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await tester.pumpAndSettle();
}

void main() {
  late RoundFixture f;

  setUp(() => f = RoundFixture());
  tearDown(() => f.cache.close());

  Future<List<Map<String, dynamic>>> items(WidgetTester tester, List<Map<String, dynamic>> doses) async {
    serveRound(f.backend);
    f.backend.on('GET', '/medication-doses/rounds', 200, doses);
    final MedicationRoundLoad load = (await tester.runAsync(() => f.repository.load(7)))!;
    return load.round.items;
  }

  Future<void> pumpSheet(WidgetTester tester, List<Map<String, dynamic>> items, {DateTime Function()? clock}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: DoseSheet(
            accountId: 7,
            items: items,
            repository: f.repository,
            newKey: () => 'k',
            clock: clock ?? () => DateTime.utc(2026, 11, 5, 1, 5),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }

  Map<String, dynamic> due(String key, {int? receivedBy, String? receivedByName}) => dose(
    key,
    prescriptionId: 10,
    status: 'DUE',
    scheduled: '2026-11-05T01:00:00Z',
    receivedBy: receivedBy,
    receivedByName: receivedByName,
  );

  testWidgets('Q_463_chuaNhan_khoaDaDungTuChoi_bamNhanThuocThiMoKhoa', (tester) async {
    f.backend.on('POST', '/medication-doses/10-202611050800/receive', 200, {});
    await pumpSheet(tester, await items(tester, [due('10-202611050800')]));

    expect(find.text('Đã dùng'), findsNothing);
    expect(find.text('Từ chối'), findsNothing);
    expect(find.text('Không thực hiện'), findsOneWidget);

    await tester.tap(find.text('Nhận thuốc'));
    await settle(tester);

    expect(f.backend.calls('POST', '/medication-doses/10-202611050800/receive'), hasLength(1));
    expect(find.text('Đã nhận: Bạn · 08:05'), findsOneWidget);
    expect(find.text('Đã dùng'), findsOneWidget);
    expect(find.text('Từ chối'), findsOneWidget);
  });

  testWidgets('Q_463_nhanTatCaThuocGioNay_goiReceiveTungLieu', (tester) async {
    f.backend.on('POST', '/medication-doses/10-202611050800/receive', 200, {});
    f.backend.on('POST', '/medication-doses/12-202611050800/receive', 200, {});
    await pumpSheet(tester, await items(tester, [due('10-202611050800'), due('12-202611050800')]));

    await tester.tap(find.text('Nhận tất cả thuốc giờ này'));
    await settle(tester);

    expect(f.backend.calls('POST', '/medication-doses/10-202611050800/receive'), hasLength(1));
    expect(f.backend.calls('POST', '/medication-doses/12-202611050800/receive'), hasLength(1));
  });

  testWidgets('Q_463_nguoiKhacNhan_hienTen_khongChoGhi', (tester) async {
    await pumpSheet(
      tester,
      await items(tester, [due('10-202611050800', receivedBy: 8, receivedByName: 'Trần Thu Hà')]),
    );

    expect(find.text('Đã nhận: Trần Thu Hà · 07:52'), findsOneWidget);
    expect(find.text('Đã dùng'), findsNothing);
    expect(find.text('Nhận thuốc'), findsNothing);
    expect(find.text('Trả lại'), findsNothing);
  });

  testWidgets('Q_463_traLai_canLyDo', (tester) async {
    f.backend.on('POST', '/medication-doses/10-202611050800/return', 200, {});
    await pumpSheet(tester, await items(tester, [due('10-202611050800', receivedBy: 7)]));

    expect(find.text('Đã nhận: Bạn · 07:52'), findsOneWidget);
    await tester.tap(find.text('Trả lại'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Xác nhận trả lại'));
    await tester.pumpAndSettle();
    expect(find.text('Nhập lý do trả lại.'), findsOneWidget);
    expect(f.backend.calls('POST', '/medication-doses/10-202611050800/return'), isEmpty);

    await tester.enterText(find.widgetWithText(TextField, 'Lý do trả lại'), 'Cầm nhầm');
    await tester.tap(find.text('Xác nhận trả lại'));
    await settle(tester);

    final call = f.backend.calls('POST', '/medication-doses/10-202611050800/return').single;
    expect(jsonDecode(call.body), {'reason': 'Cầm nhầm'});
    expect(find.text('Nhận thuốc'), findsOneWidget);
  });

  testWidgets('Q_463_nhanThuoc_doiGioDungThanhGioNhan', (tester) async {
    f.backend.on('POST', '/medication-doses/10-202611050800/receive', 200, {});
    var now = DateTime.utc(2026, 11, 5, 1, 0);
    await pumpSheet(tester, await items(tester, [due('10-202611050800')]), clock: () => now);

    now = DateTime.utc(2026, 11, 5, 1, 7);
    await tester.tap(find.text('Nhận thuốc'));
    await settle(tester);
    await tester.tap(find.text('Đã dùng'));
    await tester.pumpAndSettle();

    expect(find.widgetWithText(TextField, '05/11/2026 08:07'), findsOneWidget);
  });
}
