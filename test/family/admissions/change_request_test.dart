import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/family/admissions/change_request_screen.dart';

import '../../support/fake_backend.dart';

// 004 T047 (US5; FR-037, FR-039): người đại diện gửi yêu cầu thay đổi loại lưu trú ở Nháp (mức chăm sóc theo đánh giá của
// Bác sĩ, FR-043j, người đại diện không chọn mức); hợp đồng lấy qua
// cổng người thân (api-012); thiếu hoặc sai trường báo tại ô (ngày không có thật, trước hôm nay, trùng giá trị hiện tại); có
// gợi ý ngày và lý do; 422 của backend hiện tại màn; chỉ trực tuyến.

final _today = DateTime(2026, 11, 20);

Future<void> pumpScreen(WidgetTester tester, FakeBackend backend) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1.0;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: ChangeRequestScreen(api: backend.client(), residentId: 5, today: _today),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> choose(WidgetTester tester, String field, String option, {bool contains = false}) async {
  await tester.tap(find.text(field));
  await tester.pumpAndSettle();
  await tester.tap((contains ? find.textContaining(option) : find.text(option)).last);
  await tester.pumpAndSettle();
}

Finder dateField() => find.widgetWithText(TextField, 'Ngày hiệu lực mong muốn (dd/MM/yyyy)');
Finder endDateField() => find.widgetWithText(TextField, 'Ngày kết thúc nội trú ngắn ngày (dd/MM/yyyy)');

FakeBackend backendWithDayCareContract() => FakeBackend()
  ..on('GET', '/family-portal/residents/5/contract', 200, {
    'contracts': [
      {
        'id': 32,
        'contractNumber': 'HD-032',
        'status': 'ACTIVE',
        'residenceType': 'DAY_CARE',
        'careLevel': 'BASIC',
        'startDate': '2026-01-01',
      },
    ],
  })
  ..on('POST', '/residency-change-requests', 201, {'id': 13, 'status': 'DRAFT'});

Future<void> fillValid(WidgetTester tester) async {
  await choose(tester, 'Loại điều chỉnh', 'Loại lưu trú');
  await choose(tester, 'Giá trị mới', 'Nội trú ngắn ngày');
  await tester.enterText(endDateField(), '25/12/2026');
  await tester.enterText(dateField(), '25/11/2026');
  await tester.enterText(find.widgetWithText(TextField, 'Lý do'), 'Sau đợt đánh giá mới');
}

FakeBackend backendWithContract({String level = 'REGULAR'}) =>
    FakeBackend()..on('GET', '/family-portal/residents/5/contract', 200, {
      'contracts': [
        {
          'id': 31,
          'contractNumber': 'HD-031',
          'status': 'ACTIVE',
          'residenceType': 'LONG_TERM_RESIDENTIAL',
          'careLevel': level,
          'startDate': '2026-01-01',
        },
      ],
    });

FakeBackend backendWithFixedTermContract() => FakeBackend()
  ..on('GET', '/family-portal/residents/5/contract', 200, {
    'contracts': [
      {
        'id': 33,
        'contractNumber': 'HD-033',
        'status': 'ACTIVE',
        'residenceType': 'SHORT_TERM_RESIDENTIAL',
        'careLevel': 'BASIC',
        'startDate': '2026-11-01',
        'endDate': '2026-12-01',
        'currentEndDate': '2026-12-15',
      },
    ],
  })
  ..on('POST', '/residency-change-requests', 201, {'id': 16, 'status': 'DRAFT'});

void main() {
  testWidgets('FR_037_thieuTruong_baoTaiO_vaChuaGui', (tester) async {
    final backend = backendWithContract();
    await pumpScreen(tester, backend);

    await tester.tap(find.text('Gửi yêu cầu'));
    await tester.pumpAndSettle();

    expect(find.text('Chọn nội dung thay đổi'), findsOneWidget);
    expect(find.text('Nhập ngày hiệu lực mong muốn'), findsOneWidget);
    expect(find.text('Nhập lý do'), findsOneWidget);
    expect(backend.calls('POST', '/residency-change-requests'), isEmpty);
  });

  testWidgets('FR_039_motHopDong_tuChon_hienGiaTriHienTai', (tester) async {
    await pumpScreen(tester, backendWithContract());

    expect(find.text('Hợp đồng HD-031'), findsOneWidget);
    // D yêu cầu 2026-12-18: bỏ dòng tóm tắt hợp đồng; giá trị hiện tại hiện dưới ô giá trị mới
    expect(find.textContaining('Hiện tại: Nội trú dài hạn, mức Thường xuyên'), findsNothing);
    await tester.tap(find.text('Loại điều chỉnh'));
    await tester.pumpAndSettle();
    // Q-561: người đại diện đề nghị đổi mức chăm sóc
    expect(find.text('Mức chăm sóc'), findsOneWidget);
    await tester.tap(find.text('Loại lưu trú').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Giá trị mới'));
    await tester.pumpAndSettle();
    // loại hiện tại không có trong danh sách chọn
    expect(find.text('Nội trú dài hạn'), findsNothing);
  });

  testWidgets('FR_040_ngaySai_ngayQuaKhu_baoTaiO', (tester) async {
    final backend = backendWithContract();
    await pumpScreen(tester, backend);
    await fillValid(tester);

    await tester.enterText(dateField(), '31/02/2026');
    await tester.tap(find.text('Gửi yêu cầu'));
    await tester.pumpAndSettle();
    expect(find.text('Ngày không hợp lệ, nhập theo dạng dd/MM/yyyy'), findsOneWidget);

    await tester.enterText(dateField(), '19/11/2026');
    await tester.pumpAndSettle();
    expect(find.text('Ngày hiệu lực không được trước hôm nay'), findsOneWidget);
    expect(backend.calls('POST', '/residency-change-requests'), isEmpty);
  });

  // Kiểm thử BF-08 2026-12-18: bỏ nút chọn nhanh ngày (Ngày mai, Đầu tháng sau), ngày chọn trên lịch hoặc gõ
  testWidgets('goiY_lyDo_dienVaoO_khongConNutChonNhanhNgay', (tester) async {
    await pumpScreen(tester, backendWithContract());
    await choose(tester, 'Loại điều chỉnh', 'Loại lưu trú');

    expect(find.textContaining('Ngày mai ('), findsNothing);
    expect(find.text('Đầu tháng sau'), findsNothing);
    expect(find.text('Duyệt sau ngày này thì tính từ ngày duyệt.'), findsNothing);

    await tester.tap(find.text('Đổi lịch sinh hoạt'));
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, 'Đổi lịch sinh hoạt'), findsOneWidget);
  });

  testWidgets('FR_039_guiYeuCauDoiMuc_taoONhap_vaBaoHanhChinhHoanThien', (tester) async {
    final backend = backendWithContract()..on('POST', '/residency-change-requests', 201, {'id': 12, 'status': 'DRAFT'});
    await pumpScreen(tester, backend);
    await fillValid(tester);

    await tester.tap(find.text('Gửi yêu cầu'));
    await tester.pumpAndSettle();

    final call = backend.calls('POST', '/residency-change-requests').single;
    expect(jsonDecode(call.body), {
      'contractId': 31,
      // BF-08 FR-041: nội trú ngắn ngày kèm thời hạn (DURATION) và ngày kết thúc
      'changeTypes': ['RESIDENCE_TYPE', 'DURATION'],
      'newValue': {'residenceType': 'SHORT_TERM_RESIDENTIAL', 'endDate': '2026-12-25'},
      'requestedEffectiveDate': '2026-11-25',
      'reason': 'Sau đợt đánh giá mới',
    });
    expect(call.headers['Idempotency-Key'], matches(RegExp(r'^[0-9a-f-]{36}$')));
    expect(find.textContaining('Đã gửi yêu cầu. Theo dõi ở mục'), findsOneWidget);
  });

  testWidgets('BF08_nganNgay_thieuHoacSaiNgayKetThuc_baoTaiO_vaChuaGui', (tester) async {
    final backend = backendWithContract();
    await pumpScreen(tester, backend);
    await fillValid(tester);

    await tester.enterText(endDateField(), '');
    await tester.tap(find.text('Gửi yêu cầu'));
    await tester.pumpAndSettle();
    expect(find.text('Nhập ngày kết thúc của nội trú ngắn ngày'), findsOneWidget);

    await tester.enterText(endDateField(), '24/11/2026');
    await tester.pumpAndSettle();
    expect(find.text('Ngày kết thúc phải từ ngày hiệu lực trở đi'), findsOneWidget);
    expect(backend.calls('POST', '/residency-change-requests'), isEmpty);
  });

  testWidgets('FR_043_mucThuongXuyen_khongDuocChonBanTru', (tester) async {
    await pumpScreen(tester, backendWithContract());
    await choose(tester, 'Loại điều chỉnh', 'Loại lưu trú');
    expect(find.textContaining('Bán trú chỉ áp dụng mức chăm sóc cơ bản'), findsOneWidget);
    await tester.tap(find.text('Giá trị mới'));
    await tester.pumpAndSettle();
    expect(find.text('Bán trú'), findsNothing);
  });

  testWidgets('BF08_sangBanTru_chonNgayDen_guiKemLichDen', (tester) async {
    final backend = backendWithContract(level: 'BASIC')
      ..on('POST', '/residency-change-requests', 201, {'id': 14, 'status': 'DRAFT'});
    await pumpScreen(tester, backend);
    await choose(tester, 'Loại điều chỉnh', 'Loại lưu trú');
    await choose(tester, 'Giá trị mới', 'Bán trú');
    await tester.enterText(dateField(), '25/11/2026');
    await tester.enterText(find.widgetWithText(TextField, 'Lý do'), 'Gia đình đổi lịch sinh hoạt');

    // chưa chọn ngày đến: chặn, backend sẽ trả ARRIVAL_SCHEDULE_REQUIRED
    await tester.tap(find.text('Gửi yêu cầu'));
    await tester.pumpAndSettle();
    expect(find.text('Chọn ít nhất một ngày đến trong tuần'), findsOneWidget);
    expect(backend.calls('POST', '/residency-change-requests'), isEmpty);

    await tester.tap(find.widgetWithText(FilterChip, 'Thứ Hai'));
    await tester.tap(find.widgetWithText(FilterChip, 'Thứ Tư'));
    await tester.pumpAndSettle();
    // D yêu cầu 2026-12-18: một giờ đến, giờ về chung cho mọi ngày, không mỗi ngày một dòng
    expect(find.text('Giờ đến 07:30'), findsOneWidget);
    expect(find.text('Giờ về 17:00'), findsOneWidget);

    await tester.tap(find.text('Gửi yêu cầu'));
    await tester.pumpAndSettle();
    expect(jsonDecode(backend.calls('POST', '/residency-change-requests').single.body), {
      'contractId': 31,
      'changeTypes': ['RESIDENCE_TYPE', 'ARRIVAL_SCHEDULE'],
      'newValue': {
        'residenceType': 'DAY_CARE',
        'arrivalSchedule': [
          {'dayOfWeek': 1, 'arrivalTime': '07:30', 'departureTime': '17:00'},
          {'dayOfWeek': 3, 'arrivalTime': '07:30', 'departureTime': '17:00'},
        ],
      },
      'requestedEffectiveDate': '2026-11-25',
      'reason': 'Gia đình đổi lịch sinh hoạt',
    });
  });

  testWidgets('BF08_boChonNgayDen_khiDoiSangLoaiKhac_khongGuiLichDen', (tester) async {
    final backend = backendWithContract(level: 'BASIC')
      ..on('POST', '/residency-change-requests', 201, {'id': 15, 'status': 'DRAFT'});
    await pumpScreen(tester, backend);
    await choose(tester, 'Loại điều chỉnh', 'Loại lưu trú');
    await choose(tester, 'Giá trị mới', 'Bán trú');
    await tester.tap(find.widgetWithText(FilterChip, 'Thứ Hai'));
    await tester.pumpAndSettle();
    await choose(tester, 'Giá trị mới', 'Nội trú ngắn ngày');
    expect(find.widgetWithText(FilterChip, 'Thứ Hai'), findsNothing);
  });

  testWidgets('Q462_banTruSangDaiHan_chonLoaiPhongMongMuon_tuGuiKyThang', (tester) async {
    final backend = backendWithDayCareContract()
      ..on('GET', '/residency-change-requests/room-type-options', 200, [
        {'roomTypeId': 1, 'name': 'Phòng bốn giường', 'current': false, 'unitPrice': 6000000, 'billingPeriod': 'MONTH'},
        {'roomTypeId': 2, 'name': 'Phòng đôi', 'current': false, 'unitPrice': 9000000, 'billingPeriod': 'MONTH'},
      ]);
    await pumpScreen(tester, backend);
    await choose(tester, 'Loại điều chỉnh', 'Loại lưu trú');
    await choose(tester, 'Giá trị mới', 'Nội trú dài hạn');
    // D 2026-12-19: gia đình chọn loại phòng mong muốn, giá theo kỳ sau khi đổi; Hành chính chọn giường
    expect(backend.calls('GET', '/residency-change-requests/room-type-options').last.url.queryParameters, {
      'contractId': '32',
      'residencyFeeBillingPeriod': 'MONTH',
    });
    // dài hạn chỉ có giá tháng: không hỏi, báo và gửi kèm MONTH
    expect(find.text('Sau khi đổi, phí lưu trú tính theo tháng.'), findsOneWidget);
    expect(find.text('Tính phí sau khi đổi'), findsNothing);
    await tester.enterText(dateField(), '25/11/2026');
    await tester.enterText(find.widgetWithText(TextField, 'Lý do'), 'Gia đình muốn ở lại qua đêm');

    await tester.tap(find.text('Gửi yêu cầu'));
    await tester.pumpAndSettle();
    expect(find.text('Chọn loại phòng mong muốn'), findsOneWidget);
    expect(backend.calls('POST', '/residency-change-requests'), isEmpty);

    await choose(tester, 'Loại phòng mong muốn', 'Phòng đôi', contains: true);
    await tester.tap(find.text('Gửi yêu cầu'));
    await tester.pumpAndSettle();
    expect(jsonDecode(backend.calls('POST', '/residency-change-requests').single.body), {
      'contractId': 32,
      'changeTypes': ['RESIDENCE_TYPE', 'BED'],
      'newValue': {
        'residenceType': 'LONG_TERM_RESIDENTIAL',
        'residencyFeeBillingPeriod': 'MONTH',
        'preferredRoomTypeId': 2,
      },
      'requestedEffectiveDate': '2026-11-25',
      'reason': 'Gia đình muốn ở lại qua đêm',
    });
  });

  testWidgets('Q462_banTruSangNganNgay_batChonCachTinhPhi_guiKyDaChon', (tester) async {
    final backend = backendWithDayCareContract()
      ..on('GET', '/residency-change-requests/room-type-options', 200, [
        {'roomTypeId': 1, 'name': 'Phòng bốn giường', 'current': false, 'unitPrice': 6000000, 'billingPeriod': 'MONTH'},
        {'roomTypeId': 2, 'name': 'Phòng đôi', 'current': false, 'unitPrice': 9000000, 'billingPeriod': 'MONTH'},
      ]);
    await pumpScreen(tester, backend);
    await choose(tester, 'Loại điều chỉnh', 'Loại lưu trú');
    await choose(tester, 'Giá trị mới', 'Nội trú ngắn ngày');
    await tester.enterText(endDateField(), '25/12/2026');
    await tester.enterText(dateField(), '25/11/2026');
    await tester.enterText(find.widgetWithText(TextField, 'Lý do'), 'Gia đình đổi lịch sinh hoạt');

    await tester.tap(find.text('Gửi yêu cầu'));
    await tester.pumpAndSettle();
    expect(find.text('Chọn cách tính phí sau khi đổi'), findsOneWidget);
    expect(backend.calls('POST', '/residency-change-requests'), isEmpty);

    await choose(tester, 'Tính phí sau khi đổi', 'Theo ngày');
    expect(
      backend
          .calls('GET', '/residency-change-requests/room-type-options')
          .last
          .url
          .queryParameters['residencyFeeBillingPeriod'],
      'DAY',
    );
    await choose(tester, 'Loại phòng mong muốn', 'Phòng bốn giường', contains: true);
    await tester.tap(find.text('Gửi yêu cầu'));
    await tester.pumpAndSettle();
    final body = jsonDecode(backend.calls('POST', '/residency-change-requests').single.body) as Map<String, dynamic>;
    expect(body['newValue'], {
      'residenceType': 'SHORT_TERM_RESIDENTIAL',
      'residencyFeeBillingPeriod': 'DAY',
      'endDate': '2026-12-25',
      'preferredRoomTypeId': 1,
    });
  });

  testWidgets('BF08_hopDongBanTru_khongConLoaiLichDenRieng', (tester) async {
    // D 2026-12-19: gia đình không đề nghị đổi riêng lịch đến bán trú trên app
    await pumpScreen(tester, backendWithDayCareContract());
    await tester.tap(find.text('Loại điều chỉnh'));
    await tester.pumpAndSettle();
    expect(find.text('Lịch đến (bán trú)'), findsNothing);
    expect(find.text('Loại lưu trú'), findsWidgets);
  });

  testWidgets('Q548_noiTru_deNghiLoaiPhong_chonLoaiKhacKemGia_guiLoaiPhongMongMuon', (tester) async {
    final backend = backendWithContract()
      ..on('GET', '/residency-change-requests/room-type-options', 200, [
        {'roomTypeId': 1, 'name': 'Phòng bốn giường', 'current': true, 'unitPrice': 6000000, 'billingPeriod': 'MONTH'},
        {'roomTypeId': 2, 'name': 'Phòng đôi', 'current': false, 'unitPrice': 9000000, 'billingPeriod': 'MONTH'},
      ])
      ..on('POST', '/residency-change-requests', 201, {'id': 14, 'status': 'DRAFT'});
    await pumpScreen(tester, backend);
    await choose(tester, 'Loại điều chỉnh', 'Loại phòng');

    expect(backend.calls('GET', '/residency-change-requests/room-type-options').single.url.queryParameters, {
      'contractId': '31',
    });
    expect(find.text('Hiện tại: Phòng bốn giường'), findsOneWidget);
    await choose(tester, 'Loại phòng mong muốn', 'Phòng đôi – 9.000.000 đ/tháng');
    await tester.enterText(dateField(), '25/11/2026');
    await tester.enterText(find.widgetWithText(TextField, 'Lý do'), 'Gia đình muốn lên phòng đôi');
    await tester.tap(find.text('Gửi yêu cầu'));
    await tester.pumpAndSettle();

    expect(jsonDecode(backend.calls('POST', '/residency-change-requests').single.body), {
      'contractId': 31,
      'changeTypes': ['BED'],
      'newValue': {'preferredRoomTypeId': 2},
      'requestedEffectiveDate': '2026-11-25',
      'reason': 'Gia đình muốn lên phòng đôi',
    });
  });

  testWidgets('Q548_loaiPhongHetGiuongPhuHop_biAn', (tester) async {
    // D 2026-12-21: chỉ loại phòng còn giường Trống phù hợp mới chọn được
    final backend = backendWithContract()
      ..on('GET', '/residency-change-requests/room-type-options', 200, [
        {'roomTypeId': 1, 'name': 'Phòng bốn giường', 'current': true, 'hasFreeBed': true, 'billingPeriod': 'MONTH'},
        {'roomTypeId': 2, 'name': 'Phòng đôi', 'current': false, 'hasFreeBed': false, 'billingPeriod': 'MONTH'},
        {'roomTypeId': 3, 'name': 'Phòng đơn', 'current': false, 'hasFreeBed': true, 'billingPeriod': 'MONTH'},
      ]);
    await pumpScreen(tester, backend);
    await choose(tester, 'Loại điều chỉnh', 'Loại phòng');
    await tester.tap(find.text('Loại phòng mong muốn'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Phòng đơn'), findsOneWidget);
    expect(find.textContaining('Phòng đôi'), findsNothing);
  });

  testWidgets('Q548_coLichChuyenGiuongCho_giaiThichVaoOLoaiPhong', (tester) async {
    final backend = backendWithContract()
      ..on('GET', '/residency-change-requests/room-type-options', 200, [
        {'roomTypeId': 1, 'name': 'Phòng bốn giường', 'current': true, 'hasFreeBed': false, 'transferPending': true},
        {'roomTypeId': 2, 'name': 'Phòng đôi', 'current': false, 'hasFreeBed': false, 'transferPending': true},
      ]);
    await pumpScreen(tester, backend);
    await choose(tester, 'Loại điều chỉnh', 'Loại phòng');
    expect(find.text('Đang có lịch chuyển giường chờ thực hiện'), findsOneWidget);
  });

  testWidgets('BF08_hopDongBanTru_khongConLoaiDoiMucChamSoc', (tester) async {
    // DAY_CARE_BASIC_ONLY: bán trú chỉ có mức Cơ bản
    await pumpScreen(tester, backendWithDayCareContract());
    await tester.tap(find.text('Loại điều chỉnh'));
    await tester.pumpAndSettle();
    expect(find.text('Mức chăm sóc'), findsNothing);
  });

  testWidgets('Q550_themDichVu_chonDichVuKemGia_guiDongThem', (tester) async {
    final backend = backendWithContract()
      ..on('GET', '/residency-change-requests/service-options', 200, [
        {'serviceId': 62, 'name': 'Tập đi', 'unit': 'tháng', 'unitPrice': 800000, 'billingPeriod': 'MONTH'},
        {'serviceId': 63, 'name': 'Đưa đi khám', 'unit': 'lần', 'unitPrice': null, 'billingPeriod': 'OCCURRENCE'},
      ])
      ..on('POST', '/residency-change-requests', 201, {'id': 15, 'status': 'DRAFT'});
    await pumpScreen(tester, backend);
    await choose(tester, 'Loại điều chỉnh', 'Thêm dịch vụ');

    expect(find.text('Đưa đi khám – chưa có đơn giá'), findsOneWidget);
    await tester.enterText(dateField(), '25/11/2026');
    await tester.enterText(find.widgetWithText(TextField, 'Lý do'), 'Gia đình muốn tập đi thêm');
    await tester.tap(find.text('Gửi yêu cầu'));
    await tester.pumpAndSettle();
    expect(find.text('Chọn ít nhất một dịch vụ'), findsOneWidget);
    expect(backend.calls('POST', '/residency-change-requests'), isEmpty);

    await tester.tap(find.text('Tập đi – 800.000 đ/tháng'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gửi yêu cầu'));
    await tester.pumpAndSettle();
    expect(jsonDecode(backend.calls('POST', '/residency-change-requests').single.body), {
      'contractId': 31,
      'changeTypes': ['SERVICE'],
      'newValue': {
        'services': [
          {'serviceId': 62, 'action': 'ADD'},
        ],
      },
      'requestedEffectiveDate': '2026-11-25',
      'reason': 'Gia đình muốn tập đi thêm',
    });
  });

  testWidgets('Q564_tangMuc_guiMucMongMuon', (tester) async {
    final backend = backendWithContract()..on('POST', '/residency-change-requests', 201, {'id': 15, 'status': 'DRAFT'});
    await pumpScreen(tester, backend);
    await choose(tester, 'Loại điều chỉnh', 'Mức chăm sóc');

    expect(find.text('Hiện tại: Thường xuyên'), findsOneWidget);
    await choose(tester, 'Mức chăm sóc mong muốn', 'Đặc biệt');
    expect(find.textContaining('Bác sĩ sẽ đánh giá lại'), findsNothing);
    await tester.enterText(dateField(), '25/11/2026');
    await tester.enterText(find.widgetWithText(TextField, 'Lý do'), 'Người thân yếu hơn, cần chăm sóc nhiều hơn');
    await tester.tap(find.text('Gửi yêu cầu'));
    await tester.pumpAndSettle();

    expect(jsonDecode(backend.calls('POST', '/residency-change-requests').single.body), {
      'contractId': 31,
      'changeTypes': ['CARE_LEVEL'],
      'newValue': {'careLevel': 'SPECIAL'},
      'requestedEffectiveDate': '2026-11-25',
      'reason': 'Người thân yếu hơn, cần chăm sóc nhiều hơn',
    });
  });

  testWidgets('haMuc_khongConDongGiaiThich', (tester) async {
    await pumpScreen(tester, backendWithContract());
    await choose(tester, 'Loại điều chỉnh', 'Mức chăm sóc');
    await choose(tester, 'Mức chăm sóc mong muốn', 'Cơ bản');
    expect(find.textContaining('Bác sĩ sẽ đánh giá lại'), findsNothing);
  });

  testWidgets('Q548_banTru_khongCoLoaiPhong', (tester) async {
    await pumpScreen(tester, backendWithDayCareContract());
    await tester.tap(find.text('Loại điều chỉnh'));
    await tester.pumpAndSettle();
    expect(find.text('Loại phòng'), findsNothing);
  });

  testWidgets('BF08_hopDongNoiTru_khongCoLoaiLichDen', (tester) async {
    await pumpScreen(tester, backendWithContract());
    await tester.tap(find.text('Loại điều chỉnh'));
    await tester.pumpAndSettle();
    expect(find.text('Lịch đến (bán trú)'), findsNothing);
  });

  testWidgets('FR_037_khongCoHopDongHieuLuc_baoLienHeHanhChinh', (tester) async {
    final backend = FakeBackend()..on('GET', '/family-portal/residents/5/contract', 200, {'contracts': []});
    await pumpScreen(tester, backend);

    expect(find.textContaining('chưa có hợp đồng đang hiệu lực'), findsOneWidget);
    expect(find.text('Gửi yêu cầu'), findsNothing);
  });

  testWidgets('FR_040_422_hienLoiCuaBackend', (tester) async {
    final backend = backendWithContract()
      ..on('POST', '/residency-change-requests', 422, {
        'errorCode': 'INVALID_VALUE',
        'detail': 'Ngày hiệu lực sớm hơn ngày bắt đầu hợp đồng',
      });
    await pumpScreen(tester, backend);
    await fillValid(tester);

    await tester.tap(find.text('Gửi yêu cầu'));
    await tester.pumpAndSettle();

    expect(find.text('Ngày hiệu lực sớm hơn ngày bắt đầu hợp đồng'), findsOneWidget);
  });

  testWidgets('FR_041_doiHopDongSangBanTru_xoaGiaTriCu_khongChoChonBanTru', (tester) async {
    final backend = FakeBackend()
      ..on('GET', '/family-portal/residents/5/contract', 200, {
        'contracts': [
          {
            'id': 31,
            'contractNumber': 'HD-031',
            'status': 'ACTIVE',
            'residenceType': 'LONG_TERM_RESIDENTIAL',
            'careLevel': 'BASIC',
            'startDate': '2026-01-01',
          },
          {
            'id': 32,
            'contractNumber': 'HD-032',
            'status': 'ACTIVE',
            'residenceType': 'DAY_CARE',
            'careLevel': 'BASIC',
            'startDate': '2026-11-01',
          },
        ],
      });
    await pumpScreen(tester, backend);

    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hợp đồng HD-031').last);
    await tester.pumpAndSettle();
    await choose(tester, 'Loại điều chỉnh', 'Loại lưu trú');
    await choose(tester, 'Giá trị mới', 'Bán trú');

    // Chuyển sang hợp đồng đã là Bán trú: giá trị cũ phải xóa, Bán trú không còn trong lựa chọn
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hợp đồng HD-032').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Giá trị mới'));
    await tester.pumpAndSettle();
    expect(find.text('Bán trú'), findsNothing);
    expect(find.text('Nội trú dài hạn'), findsOneWidget);
  });

  testWidgets('BF08_hopDongCoNgayKetThuc_giaHan_guiLoaiThoiHan', (tester) async {
    final backend = backendWithFixedTermContract();
    await pumpScreen(tester, backend);
    // ngày kết thúc hiện hành (đã tính gia hạn) hiện dưới ô ngày kết thúc mới, không còn dòng tóm tắt
    await choose(tester, 'Loại điều chỉnh', 'Ngày kết thúc hợp đồng');
    expect(find.text('Giá trị mới'), findsNothing);
    expect(find.text('Hiện tại: kết thúc 15/12/2026'), findsOneWidget);
    expect(find.textContaining('liên hệ Hành chính'), findsNothing);

    await tester.enterText(find.widgetWithText(TextField, 'Ngày kết thúc mới (dd/MM/yyyy)'), '31/12/2026');
    await tester.enterText(dateField(), '25/11/2026');
    await tester.tap(find.text('Muốn gia hạn thời gian lưu trú'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Gửi yêu cầu'));
    await tester.pumpAndSettle();

    expect(jsonDecode(backend.calls('POST', '/residency-change-requests').single.body), {
      'contractId': 33,
      'changeTypes': ['DURATION'],
      'newValue': {'endDate': '2026-12-31'},
      'requestedEffectiveDate': '2026-11-25',
      'reason': 'Muốn gia hạn thời gian lưu trú',
    });
  });

  testWidgets('BF08_thoiHan_ngayTrungHienTaiHoacTruocNgayHieuLuc_baoTaiO', (tester) async {
    final backend = backendWithFixedTermContract();
    await pumpScreen(tester, backend);
    await choose(tester, 'Loại điều chỉnh', 'Ngày kết thúc hợp đồng');
    final field = find.widgetWithText(TextField, 'Ngày kết thúc mới (dd/MM/yyyy)');
    await tester.enterText(dateField(), '25/11/2026');
    await tester.enterText(find.widgetWithText(TextField, 'Lý do'), 'Gia đình đổi kế hoạch');

    await tester.enterText(field, '15/12/2026');
    await tester.tap(find.text('Gửi yêu cầu'));
    await tester.pumpAndSettle();
    expect(find.text('Ngày kết thúc mới trùng ngày hiện tại (15/12/2026)'), findsOneWidget);

    await tester.enterText(field, '20/11/2026');
    await tester.pumpAndSettle();
    expect(find.text('Ngày kết thúc phải từ ngày hiệu lực trở đi'), findsOneWidget);
    expect(backend.calls('POST', '/residency-change-requests'), isEmpty);
  });

  testWidgets('BF08_hopDongKhongCoNgayKetThuc_khongCoLoaiThoiHan', (tester) async {
    await pumpScreen(tester, backendWithContract());
    await tester.tap(find.text('Loại điều chỉnh'));
    await tester.pumpAndSettle();
    expect(find.text('Ngày kết thúc hợp đồng'), findsNothing);
  });
}
