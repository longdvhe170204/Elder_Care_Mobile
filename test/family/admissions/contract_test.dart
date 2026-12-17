import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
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

void main() {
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
}
