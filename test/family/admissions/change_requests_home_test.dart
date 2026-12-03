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
}
