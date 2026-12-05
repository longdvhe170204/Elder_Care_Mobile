import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/api/api_client.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/family/right_change_requests/family_rights_screen.dart';

import '../../support/fake_backend.dart';

// Test luồng BF-12 (2026-12-05; 012 FR-011, FR-013, FR-014, FR-050): màn "Gia đình và quyền" của app người thân. Quyền
// bật mà chưa có tác dụng ghi lý do; người đại diện lập đề nghị đổi quyền, thêm người đón mới; người thân khác chỉ tắt
// quyền của chính mình.

Map<String, dynamic> member({
  int id = 12,
  String name = 'Trần Văn Minh',
  bool representative = false,
  bool self = false,
  Map<String, dynamic> rights = const {},
}) => {
  'relationshipId': id,
  'fullName': name,
  'relationship': 'CHILD',
  'representative': representative,
  'primaryContact': representative,
  'self': self,
  'rights': rights,
};

Future<void> pumpScreen(WidgetTester tester, ApiClient api, {required bool representative}) async {
  tester.view.physicalSize = const Size(800, 2400);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: FamilyRightsScreen(
          api: api,
          residentId: 5,
          residentName: 'Nguyễn Thị Lan',
          representative: representative,
          pickEvidence: (_) async => (<int>[1], 'uy-quyen.jpg'),
        ),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> tapText(WidgetTester tester, String text) async {
  await tester.ensureVisible(find.text(text).last);
  await tester.pumpAndSettle();
  await tester.tap(find.text(text).last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('FR_011_quyenChuaCoTacDung_ghiLyDo', (tester) async {
    final backend = FakeBackend()
      ..on('GET', '/family-portal/residents/5/family-members', 200, [
        member(
          representative: true,
          self: true,
          rights: {
            'VIEW_HEALTH': {'enabled': true, 'effective': false},
            'VIEW_COSTS': {'enabled': true, 'effective': true},
          },
        ),
      ]);
    await pumpScreen(tester, backend.client(), representative: true);

    expect(find.text('Trần Văn Minh (bạn)'), findsOneWidget);
    expect(find.text(notEffectiveReason), findsOneWidget);
    expect(find.text('Có'), findsOneWidget);
  });

  testWidgets('FR_014_daiDien_themNguoiDonMoi', (tester) async {
    final backend = FakeBackend()
      ..on('GET', '/family-portal/residents/5/family-members', 200, [member(representative: true, self: true)])
      ..on('POST', '/right-change-requests', 201, {'id': 80});
    await pumpScreen(tester, backend.client(), representative: true);

    await tapText(tester, 'Đề nghị thay đổi quyền');
    await tapText(tester, 'Thêm người được phép đón mới');
    await tapText(tester, 'Gửi đề nghị');
    expect(find.text('Nhập họ tên'), findsOneWidget);
    expect(find.text('Nhập lý do'), findsOneWidget);
    expect(backend.calls('POST', '/right-change-requests'), isEmpty);

    await tester.enterText(find.widgetWithText(TextField, 'Họ tên người đón'), 'Ngô Thị Hoa');
    await tester.enterText(find.widgetWithText(TextField, 'Số điện thoại'), '0901000333');
    await tester.enterText(find.widgetWithText(TextField, 'Quan hệ với người cao tuổi'), 'Cháu');
    await tester.enterText(find.widgetWithText(TextField, 'Số giấy tờ'), '001199000333');
    await tester.enterText(find.widgetWithText(TextField, 'Lý do'), 'Cháu đón thay khi tôi đi công tác');
    await tapText(tester, 'Gửi đề nghị');

    expect(jsonDecode(backend.calls('POST', '/right-change-requests').single.body), {
      'residentId': 5,
      'reason': 'Cháu đón thay khi tôi đi công tác',
      'type': 'RIGHT',
      'right': 'PICKUP_ALLOWED',
      'newValue': true,
      'newPicker': {
        'fullName': 'Ngô Thị Hoa',
        'phoneNumber': '0901000333',
        'relationship': 'Cháu',
        'idDocumentType': 'CCCD',
        'idDocumentNumber': '001199000333',
      },
    });
    expect(find.textContaining('Đã gửi đề nghị'), findsOneWidget);
  });

  testWidgets('FR_005_daiDien_datThemNguoiDaiDien_kemAnhBangChung', (tester) async {
    final backend = FakeBackend()
      ..on('GET', '/family-portal/residents/5/family-members', 200, [
        member(representative: true, self: true),
        member(id: 13, name: 'Trần Thu Hà'),
      ])
      ..on('POST', '/files', 201, {'fileId': 601})
      ..on('POST', '/right-change-requests', 201, {'id': 81});
    await pumpScreen(tester, backend.client(), representative: true);

    await tapText(tester, 'Đề nghị thay đổi quyền');
    await tapText(tester, 'Đặt thêm người đại diện');
    await tapText(tester, 'Trần Thu Hà');
    await tester.enterText(find.widgetWithText(TextField, 'Lý do'), 'Chia việc với em gái');
    await tapText(tester, 'Gửi đề nghị');
    expect(find.text('Chụp hoặc chọn ảnh bằng chứng'), findsOneWidget);

    await tapText(tester, 'Chọn ảnh');
    await tapText(tester, 'Gửi đề nghị');
    expect(jsonDecode(backend.calls('POST', '/right-change-requests').single.body), {
      'residentId': 5,
      'reason': 'Chia việc với em gái',
      'type': 'SET_REPRESENTATIVE',
      'relationshipId': 13,
      'evidenceFileId': 601,
    });
  });

  testWidgets('FR_014_khongDaiDien_chiTatQuyenCuaMinh', (tester) async {
    final backend = FakeBackend()
      ..on('GET', '/family-portal/residents/5/family-members', 200, [
        member(
          self: true,
          rights: {
            'REGISTER_VISITS': {'enabled': true, 'effective': true},
          },
        ),
      ])
      ..on('POST', '/right-change-requests', 201, {'id': 82});
    await pumpScreen(tester, backend.client(), representative: false);

    await tapText(tester, 'Đề nghị thay đổi quyền');
    expect(find.text('Thêm người được phép đón mới'), findsNothing);
    expect(find.text('Bạn chỉ tắt được quyền của chính mình.'), findsOneWidget);
    expect(find.widgetWithText(ChoiceChip, 'Xem chi phí'), findsNothing);
    await tapText(tester, 'Đăng ký thăm');
    await tester.enterText(find.widgetWithText(TextField, 'Lý do'), 'Tôi ở xa, không đến thăm được');
    await tapText(tester, 'Gửi đề nghị');

    expect(jsonDecode(backend.calls('POST', '/right-change-requests').single.body), {
      'residentId': 5,
      'reason': 'Tôi ở xa, không đến thăm được',
      'type': 'RIGHT',
      'relationshipId': 12,
      'right': 'REGISTER_VISITS',
      'newValue': false,
    });
  });
}
