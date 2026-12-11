import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/staff/alerts/alerts_screen.dart';

import '../../support/fake_backend.dart';

// 007 T031 (US3; FR-027, FR-029, FR-033, FR-036; BR-M05-30, 31; BF-06): danh sách có tên người cao tuổi và tên loại tiếng
// Việt; chi tiết trang riêng có nơi đã chọn, GPS, Tiếp nhận, Đã tới nơi, Gọi 115; chuyển sự cố hỏi loại bằng ô lớn;
// đóng cần kết quả; mất kết nối không gửi lệnh.

final dialed = <String>[];

Future<void> pumpScreen(WidgetTester tester, FakeBackend backend) async {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: AlertsScreen(
          api: backend.client(),
          refreshEvery: const Duration(hours: 1),
          dial: (phone) async {
            dialed.add(phone);
            return true;
          },
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> openDetail(WidgetTester tester) async {
  await tester.tap(find.text('Nguyễn Thị An'));
  await tester.pumpAndSettle();
}

Map<String, dynamic> sos(String status, List<String> commands, {Map<String, dynamic>? location}) => {
  'id': 5,
  'residentId': 9001,
  'type': 'RESIDENT_HELP_REQUEST',
  'origin': 'SOS',
  'level': 'CRITICAL',
  'status': status,
  'chosenPlace': 'CORRIDOR',
  'floorName': 'Tầng 1',
  'firstAt': '2026-11-26T07:28:00Z',
  'latestAt': '2026-11-26T07:38:00Z',
  'sources': [
    {'sourceType': 'M05.SOS_PRESS', 'level': 'CRITICAL'},
    {'sourceType': 'M05.SOS_PRESS', 'level': 'CRITICAL'},
  ],
  'latestLocation': location,
  'allowedCommands': commands,
};

void stubResidents(FakeBackend backend) {
  backend.on('GET', '/residents', 200, {
    'items': [
      {
        'id': 9001,
        'personalInfo': {'fullName': 'Nguyễn Thị An'},
      },
    ],
  });
  backend.on('GET', '/incident-residents', 200, [
    {'id': 9001, 'fullName': 'Nguyễn Thị An', 'roomName': 'Phòng 101', 'floorName': 'Tầng 1'},
  ]);
}

void main() {
  late FakeBackend backend;
  setUp(() {
    backend = FakeBackend();
    dialed.clear();
    stubResidents(backend);
  });

  testWidgets('FR_027_danhSach_hienTenCuVaTenLoaiTiengViet', (tester) async {
    backend.on('GET', '/alerts', 200, [sos('NEW', [])]);
    await pumpScreen(tester, backend);
    expect(find.text('Nguyễn Thị An'), findsOneWidget);
    expect(find.textContaining('Người cao tuổi bấm nút SOS'), findsOneWidget);
    expect(find.textContaining('RESIDENT_HELP_REQUEST'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('FR_029_chiTiet_noiDaChon_tiepNhan_guiKemIdempotencyKey', (tester) async {
    backend.on('GET', '/alerts', 200, [sos('NEW', [])]);
    backend.on('GET', '/alerts/5', 200, sos('NEW', ['receive', 'call-115']));
    backend.on('POST', '/alerts/5/receive', 200);
    await pumpScreen(tester, backend);
    await openDetail(tester);
    expect(find.textContaining('Giường của cụ'), findsNothing, reason: 'giường đã nằm ở dòng Phòng · Tầng phía trên');
    expect(find.text('Cụ đang ở: Hành lang'), findsOneWidget);
    expect(find.text('Báo 2 lần, gần nhất 14:38'), findsOneWidget);

    await tester.tap(find.text('Tiếp nhận'));
    await tester.pumpAndSettle();
    expect(backend.calls('POST', '/alerts/5/receive').single.headers['Idempotency-Key'], isNotEmpty);
    expect(find.text('Đã tiếp nhận.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('FR_047f_cuBaoOTangKhac_chiMotDongNoiCuBao_khongKhungGiaiThich', (tester) async {
    final alert = {
      ...sos('NEW', ['receive']),
      'floorName': 'Tầng 1, Nhà B',
      'chosenPlace': 'CORRIDOR',
      'placeNote': 'Tầng 1, Nhà A',
    };
    backend.on('GET', '/alerts', 200, [alert]);
    backend.on('GET', '/alerts/5', 200, alert);
    await pumpScreen(tester, backend);
    await openDetail(tester);

    expect(find.text('Cụ đang ở: Hành lang · Tầng 1, Nhà A'), findsOneWidget);
    expect(find.textContaining('Giường của cụ'), findsNothing);
    expect(find.textContaining('Cụ báo ở tầng khác tầng giường'), findsNothing);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('FR_047f_cuBaoCungTang_motDongNoiCuBao', (tester) async {
    final alert = {
      ...sos('NEW', ['receive']),
      'floorName': 'Tầng 1, Nhà B',
      'chosenPlace': 'RESTROOM',
      'placeNote': 'Phòng B101, Tầng 1, Nhà B',
    };
    backend.on('GET', '/alerts', 200, [alert]);
    backend.on('GET', '/alerts/5', 200, alert);
    await pumpScreen(tester, backend);
    await openDetail(tester);

    expect(find.textContaining('Cụ đang ở: Nhà vệ sinh · Phòng B101, Tầng 1, Nhà B'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('FR_047f_cuChonChoKhac_ghiChoKhacKemTang', (tester) async {
    final alert = {
      ...sos('NEW', ['receive']),
      'chosenPlace': 'OTHER',
      'placeNote': 'Tầng 3, Nhà A',
    };
    backend.on('GET', '/alerts', 200, [alert]);
    backend.on('GET', '/alerts/5', 200, alert);
    await pumpScreen(tester, backend);
    await openDetail(tester);

    expect(find.text('Cụ đang ở: chỗ khác · Tầng 3, Nhà A'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('FR_047f_cuChuaBaoNoi_hienChuaBao', (tester) async {
    final alert = {
      ...sos('NEW', ['receive']),
      'chosenPlace': null,
      'placeNote': null,
    };
    backend.on('GET', '/alerts', 200, [alert]);
    backend.on('GET', '/alerts/5', 200, alert);
    await pumpScreen(tester, backend);
    await openDetail(tester);

    expect(find.text('Cụ chưa báo đang ở đâu'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('BR_M05_30_daToiNoi_BR_M05_31_goi115', (tester) async {
    backend.on('GET', '/alerts', 200, [sos('IN_PROGRESS', [])]);
    backend.on('GET', '/alerts/5', 200, sos('IN_PROGRESS', ['mark-arrived', 'call-115']));
    backend.on('POST', '/alerts/5/mark-arrived', 200);
    backend.on('POST', '/alerts/5/call-115', 201, {'id': 7});
    await pumpScreen(tester, backend);
    await openDetail(tester);

    await tester.tap(find.text('Ghi mốc đã tới nơi'));
    await tester.pumpAndSettle();
    expect(backend.calls('POST', '/alerts/5/mark-arrived'), hasLength(1));

    await tester.tap(find.text('Gọi cấp cứu 115'));
    await tester.pumpAndSettle();
    expect(backend.calls('POST', '/alerts/5/call-115'), hasLength(1));
    expect(dialed, ['115']);
    expect(find.text('Đã gọi được'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('FR_047h_coGps_hienChiDuong', (tester) async {
    final location = {
      'latitude': 21.0,
      'longitude': 105.8,
      'accuracyMeters': 12.4,
      'measuredAt': '2026-11-26T07:41:00Z',
    };
    backend.on('GET', '/alerts', 200, [sos('IN_PROGRESS', [])]);
    backend.on('GET', '/alerts/5', 200, sos('IN_PROGRESS', [], location: location));
    await pumpScreen(tester, backend);
    await openDetail(tester);
    expect(find.text('Vị trí GPS · sai số 12 m'), findsOneWidget);
    expect(find.text('Chỉ đường'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('FR_029_chuyenSuCo_chonLoaiBangO_guiLoai', (tester) async {
    backend.on('GET', '/alerts', 200, [sos('IN_PROGRESS', [])]);
    backend.on('GET', '/alerts/5', 200, sos('IN_PROGRESS', ['convert-to-incident']));
    backend.on('GET', '/incident-types', 200, [
      {'id': 71, 'code': 'FALL', 'name': 'Ngã', 'defaultLevel': 'CRITICAL'},
      {'id': 88, 'code': 'MEDICATION', 'name': 'Sự cố liên quan đến sử dụng thuốc', 'defaultLevel': 'MEDIUM'},
    ]);
    backend.on('POST', '/alerts/5/convert-to-incident', 201, {'id': 3});
    backend.on('GET', '/progression-types', 200, []);
    backend.on('GET', '/incidents/3', 200, {
      'id': 3,
      'status': 'NEW',
      'level': 'CRITICAL',
      'currentTypeId': 71,
      'content': {'residentId': 9001, 'incidentTypeId': 71, 'discoveredAt': '2026-11-26T07:28:00Z'},
      'progressions': [],
      'allowedCommands': ['receive'],
    });
    backend.on('POST', '/incidents/3/receive', 200);
    await pumpScreen(tester, backend);
    await openDetail(tester);

    await tester.tap(find.text('Tạo sự cố'));
    await tester.pumpAndSettle();
    expect(find.text('Chuyện gì đã xảy ra?'), findsOneWidget);
    await tester.tap(find.text('Ngã'));
    await tester.pumpAndSettle();

    expect(jsonDecode(backend.calls('POST', '/alerts/5/convert-to-incident').single.body), {'incidentTypeId': 71});
    // Mở thẳng sự cố vừa tạo và nhận xử lý luôn
    expect(find.text('Sự cố #3'), findsOneWidget);
    expect(backend.calls('POST', '/incidents/3/receive'), hasLength(1));
    expect(find.text('Đã chuyển thành sự cố, bạn là người xử lý.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  for (final (name, choice, expected) in [
    ('cungVu_ganVaoSuCoCu', 'Cùng vụ: gắn vào #3', {'existingIncidentId': 3}),
    ('vuKhac_taoSuCoRieng', 'Vụ khác: tạo sự cố riêng', {'incidentTypeId': 71, 'createDespiteOpen': true}),
  ]) {
    testWidgets('FR_041_dangCoSuCoKhanCap_$name', (tester) async {
      backend.on('GET', '/alerts', 200, [sos('IN_PROGRESS', [])]);
      backend.on('GET', '/alerts/5', 200, sos('IN_PROGRESS', ['convert-to-incident']));
      backend.on('GET', '/incident-types', 200, [
        {'id': 71, 'code': 'FALL', 'name': 'Ngã', 'defaultLevel': 'CRITICAL'},
      ]);
      backend.on('POST', '/alerts/5/convert-to-incident', 409, {
        'errorCode': 'OPEN_EMERGENCY_INCIDENT_EXISTS',
        'incidentId': 3,
      });
      await pumpScreen(tester, backend);
      await openDetail(tester);

      await tester.tap(find.text('Tạo sự cố'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Ngã'));
      await tester.pumpAndSettle();
      expect(find.text(choice), findsOneWidget);

      backend.on('POST', '/alerts/5/convert-to-incident', 201, {'id': 4});
      await tester.tap(find.text(choice));
      await tester.pumpAndSettle();

      final sent = backend.calls('POST', '/alerts/5/convert-to-incident');
      expect(jsonDecode(sent.last.body), expected);
      expect(sent.last.headers['Idempotency-Key'], isNot(sent.first.headers['Idempotency-Key']));
      await tester.pumpWidget(const SizedBox());
    });
  }

  testWidgets('FR_087_hienDanhSachTheoDoi', (tester) async {
    backend.on('GET', '/alerts', 200, [sos('IN_PROGRESS', [])]);
    backend.on('GET', '/alerts/5', 200, {
      ...sos('IN_PROGRESS', ['follow-up']),
      'followUps': [
        {'content': 'Cụ cần hỗ trợ uống nước', 'at': '2026-11-26T09:58:00Z', 'recordedBy': 'Hoàng Thị Dung'},
      ],
    });
    await pumpScreen(tester, backend);
    await openDetail(tester);
    expect(find.text('Theo dõi'), findsOneWidget);
    expect(find.text('16:58 · Hoàng Thị Dung: Cụ cần hỗ trợ uống nước'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('FR_029_dong_canKetQua', (tester) async {
    backend.on('GET', '/alerts', 200, [sos('IN_PROGRESS', [])]);
    backend.on('GET', '/alerts/5', 200, sos('IN_PROGRESS', ['close']));
    backend.on('POST', '/alerts/5/close', 200);
    await pumpScreen(tester, backend);
    await openDetail(tester);

    await tester.tap(find.text('Đóng cảnh báo'));
    await tester.pumpAndSettle();
    final confirm = find.widgetWithText(FilledButton, 'Đóng cảnh báo');
    await tester.tap(confirm);
    await tester.pump();
    expect(find.text('Nhập lý do'), findsOneWidget, reason: 'chưa tích bấm nhầm thì phải có lý do');
    expect(backend.calls('POST', '/alerts/5/close'), isEmpty);

    await tester.enterText(find.byType(TextField), 'Cụ ổn, đã đỡ về phòng');
    await tester.pump();
    await tester.tap(confirm);
    await tester.pumpAndSettle();
    expect(jsonDecode(backend.calls('POST', '/alerts/5/close').single.body), {'resolution': 'Cụ ổn, đã đỡ về phòng'});
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('BR_47_daNhan_haiNutTinhTrangCuKhongCoXuLyXong', (tester) async {
    backend.on('GET', '/alerts', 200, [sos('RECEIVED', [])]);
    backend.on(
      'GET',
      '/alerts/5',
      200,
      sos('RECEIVED', ['mark-arrived', 'start-handling', 'activate-emergency', 'call-115']),
    );
    await pumpScreen(tester, backend);
    await openDetail(tester);

    expect(find.text('Đóng cảnh báo'), findsOneWidget);
    expect(find.text('Tạo sự cố'), findsOneWidget);
    expect(find.text('Xử lý xong'), findsNothing);
    expect(find.text('Bắt đầu xử lý'), findsNothing);
    expect(find.text('Đã tới nơi'), findsNothing, reason: 'mốc tới nơi chỉ còn là chữ nhỏ tùy chọn');
    expect(find.text('Ghi mốc đã tới nơi'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('BR_47_cuOn_tichBamNham_khongCanLyDo_tuBatDauXuLyRoiDong', (tester) async {
    backend.on('GET', '/alerts', 200, [sos('RECEIVED', [])]);
    backend.on('GET', '/alerts/5', 200, sos('RECEIVED', ['start-handling', 'activate-emergency']));
    backend.on('POST', '/alerts/5/start-handling', 200);
    backend.on('POST', '/alerts/5/close', 200);
    await pumpScreen(tester, backend);
    await openDetail(tester);

    await tester.tap(find.text('Đóng cảnh báo'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cụ bấm nhầm'));
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'Đóng cảnh báo'));
    await tester.pumpAndSettle();

    expect(backend.calls('POST', '/alerts/5/start-handling'), hasLength(1), reason: 'tự bắt đầu xử lý trước khi đóng');
    expect(jsonDecode(backend.calls('POST', '/alerts/5/close').single.body), {
      'resolution': 'Cụ bấm nhầm',
      'falseAlarm': true,
    });
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('BR_47_chuaNhan_chiCoNutTiepNhan', (tester) async {
    backend.on('GET', '/alerts', 200, [sos('NEW', [])]);
    backend.on('GET', '/alerts/5', 200, sos('NEW', ['receive', 'activate-emergency', 'call-115']));
    await pumpScreen(tester, backend);
    await openDetail(tester);

    expect(find.text('Tiếp nhận'), findsOneWidget);
    expect(find.text('Đóng cảnh báo'), findsNothing);
    expect(find.text('Tạo sự cố'), findsNothing);
    expect(find.text('Chờ tiếp nhận'), findsWidgets);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('BR_47_ghiTheoDoi_chiSauKhiDaTiepNhan', (tester) async {
    backend.on('GET', '/alerts', 200, [sos('NEW', [])]);
    backend.on('GET', '/alerts/5', 200, sos('NEW', ['receive', 'follow-up']));
    await pumpScreen(tester, backend);
    await openDetail(tester);
    expect(find.text('Ghi theo dõi'), findsNothing, reason: 'chưa tiếp nhận thì chưa ghi theo dõi');
    await tester.pumpWidget(const SizedBox());

    backend.on('GET', '/alerts/5', 200, sos('RECEIVED', ['mark-arrived', 'follow-up']));
    await pumpScreen(tester, backend);
    await openDetail(tester);
    expect(find.text('Ghi theo dõi'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('BR_47_chuaCoGps_hienDongChuaCoViTri', (tester) async {
    backend.on('GET', '/alerts', 200, [sos('NEW', [])]);
    backend.on('GET', '/alerts/5', 200, sos('NEW', ['receive']));
    await pumpScreen(tester, backend);
    await openDetail(tester);
    expect(find.text('Chưa có vị trí GPS từ máy cụ.'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('BR_47_canhBaoDaChuyenSuCo_coNutMoSuCoDaTao', (tester) async {
    backend.on('GET', '/alerts', 200, [sos('CONVERTED_TO_INCIDENT', [])]);
    backend.on('GET', '/alerts/5', 200, {...sos('CONVERTED_TO_INCIDENT', []), 'incidentId': 3});
    await pumpScreen(tester, backend);
    await openDetail(tester);
    expect(find.text('Mở sự cố đã tạo'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('FR_050_matKetNoi_lenhKhongDuocGui', (tester) async {
    backend.on('GET', '/alerts', 200, [sos('NEW', [])]);
    backend.on('GET', '/alerts/5', 200, sos('NEW', ['receive']));
    await pumpScreen(tester, backend);
    await openDetail(tester);
    backend.down = true;
    await tester.tap(find.text('Tiếp nhận'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Mất kết nối'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });
  testWidgets('BF_06_chamSocDongCanhBaoNhacViec_motNutDaLamXong_guiKemLyDo', (tester) async {
    Map<String, dynamic> water(List<String> commands) => {
      ...sos('NEW', commands),
      'type': 'LOW_WATER_INTAKE',
      'origin': null,
      'level': 'LOW',
      'chosenPlace': null,
      'sources': <dynamic>[],
    };
    backend.on('GET', '/alerts', 200, [water([])]);
    backend.on('GET', '/alerts/5', 200, water(['close', 'follow-up']));
    backend.on('POST', '/alerts/5/close', 200);
    await pumpScreen(tester, backend);
    await openDetail(tester);

    await tester.tap(find.text('Đã làm xong'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), 'Đã cho cụ uống nước');
    await tester.pump();
    await tester.tap(find.text('Đóng cảnh báo'));
    await tester.pumpAndSettle();

    final sent = jsonDecode(backend.calls('POST', '/alerts/5/close').single.body) as Map<String, dynamic>;
    expect(sent, {'resolution': 'Đã cho cụ uống nước', 'reason': 'Đã cho cụ uống nước'});
    await tester.pumpWidget(const SizedBox());
  });

  group('BF_06_dongCanhBaoViecQuaHan_kemXuLyViec', () {
    Map<String, dynamic> overdue(List<String> commands, {String status = 'NEW'}) => {
      ...sos(status, commands),
      'type': 'OVERDUE_CARE_TASK',
      'origin': null,
      'level': 'MEDIUM',
      'chosenPlace': null,
      'sources': [
        {'sourceType': 'M04.TASK', 'sourceId': 7},
      ],
    };

    void stubTask(List<String> commands) {
      backend
        ..on('GET', '/care-tasks/7', 200, {
          'id': 7,
          'content': 'Tập vận động nhẹ',
          'resultType': 'PERFORMED',
          'allowedCommands': commands,
        })
        ..on('GET', '/non-performance-reason-types', 200, [
          {'id': 3, 'name': 'Người cao tuổi từ chối', 'status': 'ACTIVE'},
        ])
        ..on('GET', '/alerts', 200, [overdue([])])
        ..on('GET', '/alerts/5', 200, overdue(['close', 'follow-up']))
        ..on('POST', '/alerts/5/close', 200);
    }

    testWidgets('ghiKetQuaNgayTrongCanhBao_hienViecVaCanhBaoTuDong', (tester) async {
      stubTask(['record', 'notPerform']);
      backend.on('GET', '/result-values', 200, []);
      var recorded = false;
      backend.onRequest('POST', '/care-tasks/7/record', (_) {
        recorded = true;
        return null;
      });
      backend.onRequest(
        'GET',
        '/alerts/5',
        (_) => recorded ? {...overdue([]), 'status': 'CLOSED'} : overdue(['close', 'follow-up']),
      );
      await pumpScreen(tester, backend);
      await openDetail(tester);

      // Thấy ngay việc gì quá hạn và nút ghi kết quả, khỏi sang Checklist ca
      expect(find.text('Việc quá hạn'), findsOneWidget);
      expect(find.text('Tập vận động nhẹ'), findsOneWidget);
      await tester.tap(find.text('Ghi kết quả việc này'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Lưu kết quả'));
      await tester.pumpAndSettle();

      expect(backend.calls('POST', '/care-tasks/7/record'), hasLength(1));
      // Cảnh báo tự đóng theo việc, không gọi lệnh đóng
      expect(backend.calls('POST', '/alerts/5/close'), isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('hoanThanhMuon_ghiViecTruoc_canhBaoDaTuDongThiKhongDongLai', (tester) async {
      stubTask(['record', 'notPerform']);
      // Sau khi ghi việc, máy chủ tự đóng cảnh báo
      var recorded = false;
      backend.onRequest('POST', '/care-tasks/7/record', (_) {
        recorded = true;
        return null;
      });
      backend.onRequest(
        'GET',
        '/alerts/5',
        (_) => recorded ? {...overdue([]), 'status': 'CLOSED'} : overdue(['close', 'follow-up']),
      );
      await pumpScreen(tester, backend);
      await openDetail(tester);

      await tester.tap(find.text('Không làm được, đóng cảnh báo'));
      await tester.pumpAndSettle();
      expect(find.text('Việc đã làm xong: ghi hoàn thành muộn'), findsOneWidget);
      await tester.tap(find.text('Việc đã làm xong: ghi hoàn thành muộn'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Đã tập xong');
      await tester.pump();
      await tester.tap(find.text('Lưu và đóng cảnh báo'));
      await tester.pumpAndSettle();

      final sent = jsonDecode(backend.calls('POST', '/care-tasks/7/record').single.body) as Map<String, dynamic>;
      expect(sent, {'note': 'Đã tập xong', 'reason': 'Đã tập xong'});
      expect(backend.calls('POST', '/alerts/5/close'), isEmpty);
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('khongThucHien_batBuocLoaiLyDo_roiGhiViecVaDongCanhBao', (tester) async {
      stubTask(['record', 'notPerform']);
      backend.on('POST', '/care-tasks/7/not-perform', 200);
      await pumpScreen(tester, backend);
      await openDetail(tester);

      await tester.tap(find.text('Không làm được, đóng cảnh báo'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Việc không làm được: ghi không thực hiện'));
      await tester.pump();
      await tester.enterText(find.byType(TextField), 'Cụ từ chối tập');
      await tester.pump();
      await tester.tap(find.text('Lưu và đóng cảnh báo'));
      await tester.pump();
      expect(find.text('Chọn loại lý do không thực hiện'), findsOneWidget);
      expect(backend.calls('POST', '/care-tasks/7/not-perform'), isEmpty);

      await tester.tap(find.text('Người cao tuổi từ chối'));
      await tester.pump();
      await tester.tap(find.text('Lưu và đóng cảnh báo'));
      await tester.pumpAndSettle();

      final sent = jsonDecode(backend.calls('POST', '/care-tasks/7/not-perform').single.body) as Map<String, dynamic>;
      expect(sent, {'reasonTypeId': 3, 'note': 'Cụ từ chối tập'});
      expect(backend.calls('POST', '/alerts/5/close'), hasLength(1));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('deSau_chiDongCanhBao_khongDungToiViec', (tester) async {
      stubTask(['record', 'notPerform']);
      await pumpScreen(tester, backend);
      await openDetail(tester);

      await tester.tap(find.text('Không làm được, đóng cảnh báo'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Sẽ làm sau');
      await tester.pump();
      await tester.tap(find.text('Lưu và đóng cảnh báo'));
      await tester.pumpAndSettle();

      expect(backend.calls('POST', '/care-tasks/7/record'), isEmpty);
      expect(backend.calls('POST', '/care-tasks/7/not-perform'), isEmpty);
      expect(backend.calls('POST', '/alerts/5/close'), hasLength(1));
      await tester.pumpWidget(const SizedBox());
    });

    testWidgets('khongCoQuyenGhiViec_dongThuong', (tester) async {
      stubTask(const []);
      await pumpScreen(tester, backend);
      await openDetail(tester);

      await tester.tap(find.text('Đã làm xong'));
      await tester.pumpAndSettle();
      expect(find.text('Để việc đó sau'), findsNothing);
      await tester.enterText(find.byType(TextField), 'Đã làm');
      await tester.pump();
      await tester.tap(find.text('Đóng cảnh báo'));
      await tester.pumpAndSettle();
      expect(backend.calls('POST', '/alerts/5/close'), hasLength(1));
      await tester.pumpWidget(const SizedBox());
    });
  });
}
