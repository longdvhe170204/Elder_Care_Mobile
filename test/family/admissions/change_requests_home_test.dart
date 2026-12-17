import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/family/admissions/change_requests_home.dart';

import '../../support/fake_backend.dart';

// BF-08: lối vào "Điều chỉnh hợp đồng" có nút gửi đề nghị mới và danh sách đề nghị đã gửi để theo dõi.
void main() {
  testWidgets('BF08_loiVao_coNutGuiMoi_vaDanhSachDaGui', (tester) async {
    final backend = FakeBackend()
      ..on('GET', '/family-portal/residents/5/contract', 200, {
        'contracts': [
          {'id': 31, 'contractNumber': 'HD-031', 'status': 'ACTIVE', 'residenceType': 'LONG_TERM_RESIDENTIAL'},
        ],
      })
      ..on('GET', '/family-portal/residency-change-confirmations', 200, [])
      ..on('GET', '/residency-change-requests', 200, [
        {
          'approvalRequestId': 7,
          'contractId': 31,
          'changeTypes': ['RESIDENCE_TYPE'],
          'newValue': {'residenceType': 'DAY_CARE'},
          'requestedEffectiveDate': '2026-12-01',
          'status': 'PENDING_APPROVAL',
        },
      ]);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: ChangeRequestsHome(api: backend.client(), residentId: 5)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Gửi đề nghị mới'), findsOneWidget);
    expect(find.text('Chờ Quản lý viện duyệt'), findsOneWidget);

    await tester.tap(find.text('Gửi đề nghị mới'));
    await tester.pumpAndSettle();
    expect(find.text('Đề nghị điều chỉnh hợp đồng'), findsOneWidget);
  });

  testWidgets('BF08_choBanXacNhan_hienDauMan_ghiTenDichVu', (tester) async {
    final backend = FakeBackend()
      ..on('GET', '/family-portal/residents/5/contract', 200, {'contracts': []})
      ..on('GET', '/residency-change-requests', 200, [])
      ..on('GET', '/family-portal/residency-change-confirmations', 200, [
        {
          'id': 9,
          'residentId': 5,
          'sentAt': '2026-12-14T02:00:00Z',
          'changeTypes': ['SERVICE'],
          'newValue': {
            'services': [
              {'serviceId': 23, 'action': 'ADD'},
            ],
          },
          'serviceNames': {'23': 'Vật lý trị liệu'},
        },
        {
          'id': 10,
          'residentId': 6,
          'sentAt': '2026-12-14T02:00:00Z',
          'changeTypes': ['CARE_LEVEL'],
        },
      ]);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: ChangeRequestsHome(api: backend.client(), residentId: 5)),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Chờ bạn xác nhận'), findsOneWidget);
    expect(find.text('Thêm dịch vụ: Vật lý trị liệu'), findsOneWidget);
    expect(find.text('Mức chăm sóc: —'), findsNothing);
  });

  testWidgets('BF08_khongCoDeNghiCho_khongHienMucChoXacNhan', (tester) async {
    final backend = FakeBackend()
      ..on('GET', '/family-portal/residents/5/contract', 200, {'contracts': []})
      ..on('GET', '/residency-change-requests', 200, [])
      ..on('GET', '/family-portal/residency-change-confirmations', 200, []);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(body: ChangeRequestsHome(api: backend.client(), residentId: 5)),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Chờ bạn xác nhận'), findsNothing);
  });
}
