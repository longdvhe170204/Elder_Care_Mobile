import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/family/admissions/contract_screen.dart';

import '../../support/fake_backend.dart';

// 004 T038 (US3; FR-028): người đại diện xem hợp đồng trên app người thân qua cổng người thân; không có thao tác sửa;
// lỗi tải báo rõ kèm nút Tải lại. Phụ lục và đặt cọc chưa có trên cổng người thân (việc còn lại mục B), nên không test ở đây.

Future<void> pumpScreen(WidgetTester tester, FakeBackend backend) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(body: ContractScreen(api: backend.client())),
    ),
  );
  await tester.pumpAndSettle();
}

Map<String, dynamic> contract({int id = 31, String status = 'ACTIVE'}) => {
  'id': id,
  'contractNumber': 'HD-031',
  'residenceType': 'LONG_TERM_RESIDENTIAL',
  'startDate': '2026-11-10',
  'status': status,
};

FakeBackend withResident({List<dynamic> contracts = const []}) => FakeBackend()
  ..on('GET', '/family-portal/residents', 200, [
    {'residentId': 9, 'fullName': 'Nguyễn Văn An', 'representative': true},
  ])
  ..on('GET', '/family-portal/residents/9/contract', 200, {'contracts': contracts});

final _pdf = Uint8List.fromList('%PDF-1.4 hop dong'.codeUnits);

void main() {
  // Q-558 (D chốt 2026-12-18): người đại diện mở bản PDF hợp đồng đã ký qua bảng chia sẻ
  testWidgets('Q558_hopDongDaKy_xemBanPdf_moBangChiaSe', (tester) async {
    final backend = withResident(contracts: [contract()])
      ..onResponse(
        'GET',
        '/contracts/31/document',
        (_) => http.Response.bytes(_pdf, 200, headers: {'content-type': 'application/pdf'}),
      );
    final shared = <(Uint8List, String, String)>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: ContractScreen(
            api: backend.client(),
            share: (bytes, name, mime) async => shared.add((bytes, name, mime)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    await tester.tap(find.text('Xem bản hợp đồng (PDF)'));
    await tester.pumpAndSettle();
    expect(backend.calls('GET', '/contracts/31/document'), hasLength(1));
    expect(shared.single.$1, _pdf);
    expect(shared.single.$2, 'hop-dong-HD-031.pdf');
    expect(shared.single.$3, 'application/pdf');
  });

  testWidgets('Q558_hopDongNhapHoacDaHuy_khongCoNutPdf', (tester) async {
    final backend = withResident(
      contracts: [
        contract(status: 'DRAFT'),
        contract(id: 32, status: 'CANCELLED'),
      ],
    );
    await pumpScreen(tester, backend);
    expect(find.text('Xem bản hợp đồng (PDF)'), findsNothing);
  });

  testWidgets('Q558_taiPdfLoi_baoLoi', (tester) async {
    final backend = withResident(contracts: [contract()])
      ..on('GET', '/contracts/31/document', 403, {'detail': 'Không có quyền'});
    await pumpScreen(tester, backend);
    await tester.tap(find.text('Xem bản hợp đồng (PDF)'));
    await tester.pumpAndSettle();
    expect(find.text('Không có quyền'), findsOneWidget);
  });

  testWidgets('FR_028_hienHopDong_trangThai_vaKhongCoNutSua', (tester) async {
    final backend = withResident(contracts: [contract()]);
    await pumpScreen(tester, backend);

    expect(find.text('Hợp đồng HD-031'), findsOneWidget);
    expect(find.text('Hiệu lực'), findsOneWidget);
    expect(find.text('Nội trú dài hạn, từ 10/11/2026'), findsOneWidget);
    expect(find.text('Sửa'), findsNothing);
  });

  // Kiểm thử BF-08 2026-12-14: gia hạn bằng phụ lục đổi currentEndDate, endDate giữ ngày gốc của hợp đồng
  testWidgets('FR_028_hienNgayKetThucSauGiaHan', (tester) async {
    final backend = withResident(
      contracts: [
        {...contract(), 'endDate': '2026-12-06', 'currentEndDate': '2030-12-25'},
      ],
    );
    await pumpScreen(tester, backend);

    expect(find.text('Nội trú dài hạn, từ 10/11/2026 đến 25/12/2030'), findsOneWidget);
  });

  testWidgets('FR_028_khongGoiEndpointCuaNhanVien', (tester) async {
    final backend = withResident(contracts: [contract()]);
    await pumpScreen(tester, backend);

    expect(backend.requests.map((r) => r.url.path), isNot(contains('/api/v1/contracts')));
    expect(find.text('Xem phụ lục, đặt cọc'), findsNothing);
  });

  // Lỗi kiểm thử 2026-12-07: người thân là người đại diện của một cụ, chỉ là người thân của cụ khác; cổng trả 403 cho
  // hợp đồng của cụ không đại diện, trước đây làm hỏng cả màn ("Không có quyền").
  testWidgets('FR_028_chiDocHopDongCuaNguoiMinhDaiDien', (tester) async {
    final backend = FakeBackend()
      ..on('GET', '/family-portal/residents', 200, [
        {'residentId': 9, 'fullName': 'Nguyễn Văn An', 'representative': true},
        {'residentId': 10, 'fullName': 'Trần Thị Bình', 'representative': false},
      ])
      ..on('GET', '/family-portal/residents/9/contract', 200, {
        'contracts': [contract()],
      })
      ..on('GET', '/family-portal/residents/10/contract', 403, {
        'errorCode': 'PERMISSION_DENIED',
        'detail': 'Không có quyền',
      });
    await pumpScreen(tester, backend);

    expect(find.text('Hợp đồng HD-031'), findsOneWidget);
    expect(find.text('Không có quyền'), findsNothing);
    expect(backend.requests.map((r) => r.url.path), isNot(contains('/api/v1/family-portal/residents/10/contract')));
  });

  testWidgets('FR_028_chuaCoHopDong_bao', (tester) async {
    final backend = withResident();
    await pumpScreen(tester, backend);
    expect(find.text('Chưa có hợp đồng nào.'), findsOneWidget);
    expect(find.text('Phí chăm sóc đã gồm'), findsNothing);
  });

  // Q-464: cổng người thân hiện những việc đã gồm trong phí chăm sóc theo mức (cùng danh sách với cổng web)
  testWidgets('Q_464_coHopDong_hienPhiChamSocDaGom', (tester) async {
    final backend = withResident(contracts: [contract()]);
    await pumpScreen(tester, backend);

    expect(find.text('Phí chăm sóc đã gồm'), findsOneWidget);
    expect(find.text('Hỗ trợ vệ sinh cá nhân, tắm rửa'), findsOneWidget);
    expect(find.text('Xoa bóp, tập nhẹ và sinh hoạt chung theo lịch của viện'), findsOneWidget);
  });

  testWidgets('FR_028_matMang_baoVaTaiLai', (tester) async {
    final backend = FakeBackend()..down = true;
    await pumpScreen(tester, backend);
    expect(find.textContaining('Không kết nối được máy chủ'), findsOneWidget);

    backend
      ..down = false
      ..on('GET', '/family-portal/residents', 200, [
        {'residentId': 9, 'fullName': 'Nguyễn Văn An', 'representative': true},
      ])
      ..on('GET', '/family-portal/residents/9/contract', 200, {
        'contracts': [contract()],
      });
    await tester.tap(find.text('Tải lại'));
    await tester.pumpAndSettle();
    expect(find.text('Hợp đồng HD-031'), findsOneWidget);
  });
  // D yêu cầu 2026-12-20: màn Hợp đồng liệt kê phụ lục (bỏ phụ lục đã hủy), xếp theo số, đã ký thì xem được bản scan
  testWidgets('BF08_phuLuc_hienTheoSo_boDaHuy_xemBanDaKy', (tester) async {
    final backend = withResident(contracts: [contract()])
      ..on('GET', '/residency-change-requests', 200, [
        {
          'changeTypes': ['DURATION'],
          'addendum': {'addendumNo': 4, 'status': 'APPLIED', 'effectiveDate': '2026-12-20', 'signedFileId': 7},
        },
        {
          'changeTypes': ['CARE_LEVEL', 'BED'],
          'addendum': {'addendumNo': 3, 'status': 'PENDING_SIGNATURE', 'effectiveDate': '2026-12-26'},
        },
        {
          'changeTypes': ['SERVICE'],
          'addendum': {'addendumNo': 2, 'status': 'CANCELLED', 'effectiveDate': '2026-12-20'},
        },
      ]);
    await pumpScreen(tester, backend);
    expect(find.text('Phụ lục 03 · hiệu lực 26/12/2026'), findsOneWidget);
    expect(find.text('Mức chăm sóc, Loại phòng'), findsOneWidget);
    expect(find.text('Chờ ký'), findsOneWidget);
    expect(find.text('Phụ lục 04 · hiệu lực 20/12/2026'), findsOneWidget);
    expect(find.text('Đã áp dụng'), findsOneWidget);
    expect(find.textContaining('Phụ lục 02'), findsNothing);
    expect(find.text('Xem phụ lục đã ký'), findsOneWidget);
    expect(
      tester.getTopLeft(find.textContaining('Phụ lục 03')).dy,
      lessThan(tester.getTopLeft(find.textContaining('Phụ lục 04')).dy),
    );
  });
}
