import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/staff/my_work/my_work_section.dart';
import 'package:mobile/staff/procurement/record_purchase_screen.dart';

import '../../support/fake_backend.dart';

// Ghi đã mua trên app nhân viên (019 BF-18 bước 5, đề xuất U7 2026-12-04): mở từ Việc của tôi, chụp hóa đơn tải lên
// POST /files rồi gửi POST /procurement-requests/{id}/record-purchased kèm Idempotency-Key; ngày mua không sau hôm nay.
// Q-543: không kiểm vượt, không lý do vượt, không tự ứng. Q-544: yêu cầu tài sản chưa gắn tài sản thì ghi đã mua trên web.

const _approved = {
  'id': 42,
  'departmentId': 3,
  'type': 'INGREDIENT',
  'reason': 'Hết gạo',
  'lines': [
    {'id': 1, 'name': 'Gạo', 'quantity': 50, 'estimatedUnitPrice': 30000},
  ],
  'estimatedTotal': 1500000,
  'approvedAmount': 1500000,
  'status': 'APPROVED',
  'linkedSourceTotal': 0,
  'allowedCommands': ['record-purchased', 'cancel'],
};

void main() {
  late FakeBackend backend;
  late int photos;

  setUp(() {
    backend = FakeBackend();
    photos = 0;
    backend.on('GET', '/procurement-requests/42', 200, _approved);
    backend.on('POST', '/files', 201, {'fileId': 701});
  });

  Future<(List<int>, String)?> fakePhoto() async {
    photos++;
    return (utf8.encode('jpeg'), 'hoa-don-$photos.jpg');
  }

  Future<void> pump(WidgetTester tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: RecordPurchaseScreen(api: backend.client(), requestId: 42, pickPhoto: fakePhoto, today: '2026-12-04'),
      ),
    );
    await tester.pumpAndSettle();
  }

  testWidgets('batBuocTruong_roiGuiLenhKemAnhChungTu', (tester) async {
    backend.on('POST', '/procurement-requests/42/record-purchased', 200, {});
    await pump(tester);
    expect(find.text('Gạo × 50'), findsOneWidget);
    expect(find.text('Số được duyệt: 1.500.000 đ'), findsOneWidget);
    expect(find.text('04/12/2026'), findsOneWidget);

    await tester.ensureVisible(find.text('Lưu đã mua'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu đã mua'));
    await tester.pumpAndSettle();
    expect(find.text('Nhập số tiền thực tế'), findsOneWidget);
    expect(find.text('Nhập nhà cung cấp'), findsOneWidget);
    expect(find.text('Chụp ảnh hóa đơn hoặc phiếu bán hàng'), findsOneWidget);
    expect(backend.calls('POST', '/procurement-requests/42/record-purchased'), isEmpty);

    await tester.enterText(find.byKey(const Key('purchase-actual')), '1450000');
    await tester.enterText(find.byKey(const Key('purchase-supplier')), 'Chợ Bến Thành');
    await tester.tap(find.text('Chụp hóa đơn'));
    await tester.pumpAndSettle();
    expect(find.text('Đã có 1 ảnh chứng từ'), findsOneWidget);
    // Q-543: bỏ đánh dấu tự ứng
    expect(find.textContaining('tự ứng'), findsNothing);
    await tester.ensureVisible(find.text('Lưu đã mua'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu đã mua'));
    await tester.pumpAndSettle();

    expect(backend.calls('POST', '/files'), hasLength(1));
    final call = backend.calls('POST', '/procurement-requests/42/record-purchased').single;
    expect(call.headers['Idempotency-Key'], isNotEmpty);
    expect(jsonDecode(call.body), {
      'actualAmount': 1450000,
      'purchasedOn': '2026-12-04',
      'supplier': 'Chợ Bến Thành',
      'receiptFileIds': [701],
    });
  });

  testWidgets('Q543_vuotSoDuocDuyet_khongCanLyDo_loiBackendGiuGiaTri', (tester) async {
    backend.on('POST', '/procurement-requests/42/record-purchased', 409, {
      'status': 409,
      'errorCode': 'STATE_CHANGED',
      'detail': 'Yêu cầu đang ở trạng thái Đã hủy, không thực hiện được lệnh',
    });
    await pump(tester);
    await tester.enterText(find.byKey(const Key('purchase-actual')), '1800000');
    await tester.pump();
    expect(find.textContaining('Vượt số được duyệt'), findsNothing);
    expect(find.byKey(const Key('purchase-reason')), findsNothing);
    await tester.enterText(find.byKey(const Key('purchase-supplier')), 'Chợ');
    await tester.tap(find.text('Chụp hóa đơn'));
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Lưu đã mua'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu đã mua'));
    await tester.pumpAndSettle();
    expect(find.text('Yêu cầu đang ở trạng thái Đã hủy, không thực hiện được lệnh'), findsOneWidget);

    backend.on('POST', '/procurement-requests/42/record-purchased', 200, {});
    await tester.ensureVisible(find.text('Lưu đã mua'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu đã mua'));
    await tester.pumpAndSettle();
    // Ảnh đã tải ở lần trước dùng lại
    expect(backend.calls('POST', '/files'), hasLength(1));
    final calls = backend.calls('POST', '/procurement-requests/42/record-purchased');
    expect(calls, hasLength(2));
    expect(jsonDecode(calls.last.body), isNot(contains('reason')));
  });

  testWidgets('daGhiHoacKhongPhuTrach_khongHienForm', (tester) async {
    backend.on('GET', '/procurement-requests/42', 200, {
      ..._approved,
      'status': 'PENDING_RECONCILIATION',
      'allowedCommands': <String>[],
    });
    await pump(tester);
    expect(find.textContaining('không còn chờ bạn ghi đã mua'), findsOneWidget);
    expect(find.text('Lưu đã mua'), findsNothing);
  });

  testWidgets('Q544_taiSanChuaGanTaiSan_ghiDaMuaTrenWeb_khongHienForm', (tester) async {
    backend.on('GET', '/procurement-requests/42', 200, {
      ..._approved,
      'type': 'ASSET',
      'advance': {'amount': 1500000, 'date': '2026-12-01', 'method': 'CASH'},
    });
    await pump(tester);
    expect(find.text('Kế toán đã đưa tiền: 1.500.000 đ'), findsOneWidget);
    expect(find.textContaining('Yêu cầu tài sản ghi đã mua trên web'), findsOneWidget);
    expect(find.text('Lưu đã mua'), findsNothing);
  });

  testWidgets('Q544_taiSanDaGanTaiSan_vanGhiDaMuaTrenApp', (tester) async {
    backend.on('GET', '/procurement-requests/42', 200, {..._approved, 'type': 'ASSET', 'linkedSourceTotal': 1500000});
    await pump(tester);
    expect(find.textContaining('Yêu cầu tài sản ghi đã mua trên web'), findsNothing);
    expect(find.text('Lưu đã mua'), findsOneWidget);
  });

  testWidgets('viecCuaToi_ghiDaMuaMoManApp_buocKhacVanLamTrenWeb', (tester) async {
    backend.on('GET', '/me/work-items', 200, {
      'total': 2,
      'items': [
        {
          'flow': 'PROCUREMENT',
          'subject': {'type': 'PROCUREMENT_REQUEST', 'id': 42},
          'title': 'Yêu cầu mua sắm #42',
          'steps': ['RECORD_PURCHASE'],
          'since': '2026-12-01T02:00:00Z',
        },
        {
          'flow': 'PROCUREMENT',
          'subject': {'type': 'PROCUREMENT_REQUEST', 'id': 43},
          'title': 'Yêu cầu mua sắm #43',
          'steps': ['RECONCILE_PURCHASE'],
          'since': '2026-12-01T02:00:00Z',
        },
      ],
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: SingleChildScrollView(
            child: MyWorkSection(
              api: backend.client(),
              onOpenApproval: (id, code) async {},
              pickPhoto: fakePhoto,
              pickFromGallery: null,
            ),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Ghi đã mua · chờ từ 01/12/2026'), findsOneWidget);
    expect(find.text('Đối chiếu chứng từ · chờ từ 01/12/2026 · Làm trên web'), findsOneWidget);

    await tester.tap(find.text('Yêu cầu mua sắm #43'));
    await tester.pumpAndSettle();
    expect(find.text('Ghi đã mua yêu cầu #43'), findsNothing);

    await tester.tap(find.text('Yêu cầu mua sắm #42'));
    await tester.pumpAndSettle();
    expect(find.text('Ghi đã mua yêu cầu #42'), findsOneWidget);
    expect(find.text('Chọn ảnh có sẵn'), findsNothing);
  });
}
