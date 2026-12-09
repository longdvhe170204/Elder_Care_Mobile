import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/staff/medication/medication_round_gateway.dart';
import 'package:mobile/staff/medication/prn_screen.dart';

import '../../support/fake_backend.dart';

// Thuốc dùng khi cần trên app nhân viên (006 T046; BR-M07-04, FR-024, FR-025; Q-504, Q-506): danh sách đơn khi cần,
// việc cần làm lên đầu; bị chặn thì "sớm nhất được dùng lúc …", không có nút vượt chặn; ghi lần dùng bắt buộc lý do,
// chỉ số không bắt buộc; 409 PRN_LIMIT_EXCEEDED báo giờ sớm nhất; ghi hiệu quả; Bác sĩ đồng ý khi đơn yêu cầu.

Map<String, dynamic> _order(
  int id, {
  bool canNow = true,
  String? earliest,
  int awaiting = 0,
  bool available = true,
  bool doctor = false,
}) => {
  'prescriptionId': id,
  'residentId': 77,
  'medicationId': 20,
  'dosage': 1,
  'dosageUnit': 'viên',
  'indication': 'Sốt trên 38,5 độ; Đau đầu',
  'usesIn24h': 1,
  'maxDosesPer24h': 4,
  'lastAdministeredAt': '2026-11-05T00:00:00Z',
  'canAdministerNow': canNow,
  'earliestNextAllowedTime': ?earliest,
  'medicationAvailable': available,
  'requiresDoctorAgreement': doctor,
  'awaitingEffectiveness': awaiting,
};

void main() {
  late FakeBackend backend;

  setUp(() {
    backend = FakeBackend();
    backend.on('GET', '/residents/77', 200, {
      'id': 77,
      'personalInfo': {'fullName': 'Nguyễn Thị Lan'},
      'activeHealthItems': [
        {
          'type': 'ALLERGY',
          'status': 'ACTIVE',
          'allergen': {'name': 'Penicillin'},
        },
      ],
    });
    backend.on('GET', '/medications/20', 200, {'id': 20, 'name': 'Paracetamol', 'concentration': '500 mg'});
    backend.on('GET', '/prn-doctors', 200, [
      {'accountId': 4, 'fullName': 'Phạm Đức Bình'},
    ]);
  });

  void prescription(int id, {bool doctor = false}) {
    backend.on('GET', '/prescriptions/$id', 200, {
      'id': id,
      'medicationId': 20,
      'dosage': 1,
      'route': 'Uống',
      'prescriptionType': 'PRN',
      'minIntervalMinutes': 240,
      'maxDosesPer24h': 4,
      'requiresDoctorAgreement': doctor,
      'requiredMeasurements': ['BODY_TEMPERATURE'],
      'measurementConditions': [
        {'metric': 'BODY_TEMPERATURE', 'minValue': 38.5},
      ],
    });
  }

  Future<void> pump(WidgetTester tester) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: PrnScreen(
          gateway: ApiMedicationRoundGateway(backend.client()),
          newKey: () => 'k-1',
          clock: () => DateTime.utc(2026, 11, 5, 5, 0),
        ),
      ),
    );
    await settle(tester);
  }

  testWidgets('BR_M07_04_danhSach_viecCanLamLenDau_biChanKhongCoNutGhi', (tester) async {
    backend.on('GET', '/prn-orders', 200, [
      _order(10),
      _order(11, canNow: false, earliest: '2026-11-05T06:00:00Z'),
      _order(12, available: false),
    ]);
    prescription(11);
    backend.on('GET', '/prescriptions/11/prn-administrations', 200, {
      'prescriptionId': 11,
      'administrations': <Object>[],
      'canAdministerNow': false,
      'earliestNextAllowedTime': '2026-11-05T06:00:00Z',
    });
    await pump(tester);

    final statuses = ['Hết thuốc dùng được', 'Chưa đủ giờ, sớm nhất 13:00', 'Dùng được'];
    final ys = [for (final s in statuses) tester.getTopLeft(find.text(s)).dy];
    expect(ys, [...ys]..sort());
    expect(find.text('Đã dùng 1/4 lần trong 24 giờ · gần nhất 07:00'), findsNWidgets(3));

    await tester.tap(find.text('Chưa đủ giờ, sớm nhất 13:00'));
    await settle(tester);
    expect(find.text('Dị ứng: Penicillin'), findsOneWidget);
    expect(
      find.text('Chưa được dùng tiếp: sớm nhất được dùng lúc 13:00. Không có thao tác vượt chặn; cần thì báo bác sĩ.'),
      findsOneWidget,
    );
    expect(find.text('Ghi lần dùng'), findsNothing);
  });

  testWidgets('FR_024_ghiLanDung_lyDoBatBuoc_chiSoKhongBatBuoc_guiDungThan', (tester) async {
    backend.on('GET', '/prn-orders', 200, [_order(10)]);
    prescription(10);
    backend.on('GET', '/prescriptions/10/prn-administrations', 200, {
      'prescriptionId': 10,
      'administrations': <Object>[],
      'canAdministerNow': true,
    });
    backend.on('POST', '/prescriptions/10/prn-administrations', 201);
    await pump(tester);

    await tester.tap(find.text('Nguyễn Thị Lan'));
    await settle(tester);
    expect(find.text('Cách ít nhất 4 giờ · tối đa 4 lần/24 giờ'), findsOneWidget);
    await tester.tap(find.text('Ghi lần dùng'));
    await tester.pumpAndSettle();
    expect(find.text('Ngưỡng của đơn: Nhiệt độ từ 38,5 °C'), findsOneWidget);
    expect(find.widgetWithText(TextField, '05/11/2026 12:00'), findsOneWidget);

    await tester.tap(find.text('Lưu lần dùng'));
    await tester.pumpAndSettle();
    expect(find.text('Nhập lý do dùng thuốc khi cần.'), findsOneWidget);
    expect(backend.calls('POST', '/prescriptions/10/prn-administrations'), isEmpty);

    await tester.tap(find.text('Đau đầu'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu lần dùng'));
    await settle(tester);

    final call = backend.calls('POST', '/prescriptions/10/prn-administrations').single;
    expect(call.headers['Idempotency-Key'], 'k-1');
    expect(jsonDecode(call.body), {'administeredAt': '2026-11-05T12:00:00+07:00', 'dosage': 1, 'reason': 'Đau đầu'});
    expect(find.text('Đã ghi lần dùng Paracetamol 500 mg cho Nguyễn Thị Lan.'), findsOneWidget);
  });

  testWidgets('BR_M07_04_vuotGioiHan409_baoGioSomNhat', (tester) async {
    backend.on('GET', '/prn-orders', 200, [_order(10)]);
    prescription(10);
    backend.on('GET', '/prescriptions/10/prn-administrations', 200, {
      'prescriptionId': 10,
      'administrations': <Object>[],
      'canAdministerNow': true,
    });
    backend.on('POST', '/prescriptions/10/prn-administrations', 409, {
      'errorCode': 'PRN_LIMIT_EXCEEDED',
      'detail': 'Chưa đủ khoảng cách tối thiểu.',
      'earliestAllowedAt': '2026-11-05T06:30:00Z',
    });
    await pump(tester);

    await tester.tap(find.text('Nguyễn Thị Lan'));
    await settle(tester);
    await tester.tap(find.text('Ghi lần dùng'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Lý do dùng (bắt buộc)'), 'Sốt');
    await tester.tap(find.text('Lưu lần dùng'));
    await settle(tester);

    expect(
      find.text('Chưa đủ khoảng cách tối thiểu. Sớm nhất được dùng lúc 13:30. Cần thì báo bác sĩ.'),
      findsOneWidget,
    );
  });

  testWidgets('Q504_donCanBacSiDongY_chonBacSi_guiAgreedDoctorId', (tester) async {
    backend.on('GET', '/prn-orders', 200, [_order(10, doctor: true)]);
    prescription(10, doctor: true);
    backend.on('GET', '/prescriptions/10/prn-administrations', 200, {
      'prescriptionId': 10,
      'administrations': <Object>[],
      'canAdministerNow': true,
    });
    backend.on('POST', '/prescriptions/10/prn-administrations', 201);
    await pump(tester);

    await tester.tap(find.text('Nguyễn Thị Lan'));
    await settle(tester);
    await tester.tap(find.text('Ghi lần dùng'));
    await tester.pumpAndSettle();
    expect(find.text('Đơn yêu cầu Bác sĩ đồng ý trước mỗi lần dùng.'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Lý do dùng (bắt buộc)'), 'Sốt');
    await tester.enterText(find.widgetWithText(TextField, 'Nhiệt độ trước khi dùng (°C)'), '39');
    await tester.tap(find.text('Chưa chọn'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Phạm Đức Bình').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu lần dùng'));
    await settle(tester);

    expect(jsonDecode(backend.calls('POST', '/prescriptions/10/prn-administrations').single.body), {
      'administeredAt': '2026-11-05T12:00:00+07:00',
      'dosage': 1,
      'reason': 'Sốt',
      'agreedDoctorId': 4,
      'measurements': [
        {'code': 'BODY_TEMPERATURE', 'value': 39.0},
      ],
    });
  });

  testWidgets('BR_M07_04_ghiHieuQua_batBuocNoiDung', (tester) async {
    backend.on('GET', '/prn-orders', 200, [_order(10, awaiting: 1)]);
    prescription(10);
    backend.on('GET', '/prescriptions/10/prn-administrations', 200, {
      'prescriptionId': 10,
      'administrations': [
        {'id': 55, 'administeredAt': '2026-11-05T03:00:00Z', 'dosage': 1, 'reason': 'Sốt'},
      ],
      'canAdministerNow': true,
    });
    backend.on('POST', '/prescriptions/10/prn-administrations/55/effectiveness', 201);
    await pump(tester);

    expect(find.text('Chờ ghi hiệu quả (1)'), findsOneWidget);
    await tester.tap(find.text('Nguyễn Thị Lan'));
    await settle(tester);
    expect(find.text('Lần dùng lúc 10:00 chưa ghi hiệu quả'), findsOneWidget);
    await tester.tap(find.text('Ghi hiệu quả'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu hiệu quả'));
    await tester.pumpAndSettle();
    expect(find.text('Nhập hiệu quả sau khi dùng thuốc.'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Hiệu quả'), 'Hạ sốt sau 30 phút');
    await tester.tap(find.text('Lưu hiệu quả'));
    await settle(tester);

    expect(jsonDecode(backend.calls('POST', '/prescriptions/10/prn-administrations/55/effectiveness').single.body), {
      'effectiveness': 'Hạ sốt sau 30 phút',
    });
    expect(find.text('Đã ghi hiệu quả lần dùng Paracetamol 500 mg.'), findsOneWidget);
  });
}

Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await tester.pumpAndSettle();
}
