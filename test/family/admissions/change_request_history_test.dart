import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart' show Uint8List;
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/family/admissions/change_request_history_screen.dart';

import '../../support/fake_backend.dart';

// 004 FR-039: người đại diện xem các yêu cầu thay đổi lưu trú đã gửi theo hợp đồng của người thân, mới nhất trước, kèm
// trạng thái theo yêu cầu phê duyệt và phụ lục.

Future<void> pump(WidgetTester tester, FakeBackend backend) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(body: ChangeRequestHistory(api: backend.client(), residentId: 5)),
    ),
  );
  await tester.pumpAndSettle();
}

FakeBackend backend(List<Map<String, dynamic>> rows) => FakeBackend()
  ..on('GET', '/family-portal/residents/5/contract', 200, {
    'contracts': [
      {'id': 31, 'contractNumber': 'HD-2026-000031', 'status': 'ACTIVE'},
    ],
  })
  ..on('GET', '/residency-change-requests', 200, rows);

void main() {
  testWidgets('FR_039_lichSuYeuCau_moiNhatTruoc_trangThaiTheoPhuLuc', (tester) async {
    final b = backend([
      {
        'approvalRequestId': 6,
        'contractId': 31,
        'changeTypes': ['RESIDENCE_TYPE'],
        'newValue': {'residenceType': 'DAY_CARE'},
        'requestedEffectiveDate': '2026-12-01',
        'reason': 'Gia đình đổi lịch sinh hoạt',
        'status': 'PENDING_APPROVAL',
      },
      {
        'approvalRequestId': 9,
        'contractId': 31,
        'changeTypes': ['RESIDENCE_TYPE'],
        'newValue': {'residenceType': 'SHORT_TERM_RESIDENTIAL'},
        'requestedEffectiveDate': '2026-12-05',
        'reason': 'Ở lại qua đêm',
        'status': 'APPROVED',
        'addendum': {'status': 'PENDING_SIGNATURE', 'effectiveDate': '2026-12-05'},
      },
    ]);
    await pump(tester, b);

    expect(b.calls('GET', '/residency-change-requests').single.url.queryParameters['contractId'], '31');
    expect(find.text('Loại lưu trú: Nội trú ngắn ngày'), findsOneWidget);
    expect(find.text('Đã duyệt, chờ ký phụ lục với viện'), findsOneWidget);
    expect(find.text('Chờ Quản lý viện duyệt'), findsOneWidget);
    final newer = tester.getTopLeft(find.text('Loại lưu trú: Nội trú ngắn ngày')).dy;
    final older = tester.getTopLeft(find.text('Loại lưu trú: Bán trú')).dy;
    expect(newer, lessThan(older));
  });

  testWidgets('M3_moTuThongBao_motNguoi_moThangLichSu', (tester) async {
    final b = backend([])
      ..on('GET', '/residents', 200, {
        'items': [
          {
            'id': 5,
            'personalInfo': {'fullName': 'Nguyễn Thị Lan'},
          },
        ],
      });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ChangeRequestHistoryFromNotice(api: b.client()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Bạn chưa gửi đề nghị điều chỉnh hợp đồng nào.'), findsOneWidget);
    expect(b.calls('GET', '/family-portal/residents/5/contract'), hasLength(1));
  });

  testWidgets('M3_moTuThongBao_nhieuNguoi_chonNguoiRoiXemLichSu', (tester) async {
    final b = backend([])
      ..on('GET', '/residents', 200, {
        'items': [
          {
            'id': 5,
            'personalInfo': {'fullName': 'Nguyễn Thị Lan'},
          },
          {
            'id': 6,
            'personalInfo': {'fullName': 'Trần Văn Bình'},
          },
        ],
      })
      ..on('GET', '/family-portal/residents/5/contract', 200, {
        'contracts': [
          {'id': 31, 'contractNumber': 'HD-031', 'status': 'ACTIVE'},
        ],
      });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: ChangeRequestHistoryFromNotice(api: b.client()),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.text('Trần Văn Bình'), findsOneWidget);
    await tester.tap(find.text('Nguyễn Thị Lan'));
    await tester.pumpAndSettle();
    expect(find.text('Bạn chưa gửi đề nghị điều chỉnh hợp đồng nào.'), findsOneWidget);
  });

  testWidgets('FR_039_chuaGuiYeuCau_baoRong', (tester) async {
    await pump(tester, backend([]));
    expect(find.text('Bạn chưa gửi đề nghị điều chỉnh hợp đồng nào.'), findsOneWidget);
  });

  Map<String, dynamic> row(String status, {Map<String, dynamic>? addendum}) => {
    'approvalRequestId': 7,
    'contractId': 31,
    'changeTypes': ['RESIDENCE_TYPE'],
    'newValue': {'residenceType': 'DAY_CARE'},
    'requestedEffectiveDate': '2026-12-01',
    'status': status,
    'addendum': ?addendum,
  };

  Future<List<String>> phases(WidgetTester tester) async => [
    for (final e in tester.widgetList<Icon>(find.byType(Icon))) e.semanticLabel ?? '',
  ];

  // BF-08: người đại diện theo dõi từng bước: gửi → Hành chính hoàn thiện → duyệt → ký phụ lục → có hiệu lực
  testWidgets('BF08_theoDoiTungBuoc_chuKyPhuLuc_laBuocHienTai', (tester) async {
    await pump(
      tester,
      backend([
        row('APPROVED', addendum: {'status': 'PENDING_SIGNATURE'}),
      ]),
    );
    expect(find.text('Ký phụ lục hợp đồng tại viện'), findsOneWidget);
    expect(await phases(tester), ['Đã xong', 'Đã xong', 'Đã xong', 'Đang ở bước này', 'Chưa tới']);
  });

  // Q-559 (D chốt 2026-12-18): Hành chính hẹn ngày ký thì lịch sử hiện ngày hẹn
  testWidgets('Q559_choKy_daHen_hienNgayHenKy', (tester) async {
    await pump(
      tester,
      backend([
        row('APPROVED', addendum: {'status': 'PENDING_SIGNATURE', 'signingAppointmentDate': '2026-12-22'}),
      ]),
    );
    expect(find.text('Ký phụ lục hợp đồng tại viện ngày 22/12/2026'), findsOneWidget);
    expect(find.textContaining('hẹn ký phụ lục tại viện ngày 22/12/2026'), findsOneWidget);
  });

  testWidgets('BF08_theoDoiTungBuoc_choHieuLuc_hienNgayHieuLuc', (tester) async {
    await pump(
      tester,
      backend([
        row('APPROVED', addendum: {'status': 'PENDING_EFFECTIVE', 'effectiveDate': '2026-12-10'}),
      ]),
    );
    expect(find.text('Có hiệu lực từ 10/12/2026'), findsOneWidget);
    expect(await phases(tester), ['Đã xong', 'Đã xong', 'Đã xong', 'Đã xong', 'Đang ở bước này']);
  });

  testWidgets('BF08_theoDoiTungBuoc_tuChoi_dungOBuocDuyet', (tester) async {
    await pump(tester, backend([row('REJECTED')]));
    await tester.tap(find.text('Đã xong (1)'));
    await tester.pumpAndSettle();
    expect(await phases(tester), ['Đã xong', 'Đã xong', 'Dừng ở bước này', 'Chưa tới', 'Chưa tới']);
  });

  testWidgets('BF08_daApDung_moiBuocDaXong', (tester) async {
    await pump(tester, backend([row('APPLIED')]));
    await tester.tap(find.text('Đã xong (1)'));
    await tester.pumpAndSettle();
    expect(await phases(tester), List.filled(5, 'Đã xong'));
  });

  testWidgets('BF08_daHuy_khongHienBuoc', (tester) async {
    await pump(tester, backend([row('CANCELLED')]));
    await tester.tap(find.text('Đã xong (1)'));
    await tester.pumpAndSettle();
    expect(find.text('Đã hủy'), findsOneWidget);
    expect(find.text('Gửi đề nghị'), findsNothing);
  });

  // Lịch sử: đề nghị đã kết thúc ở tab "Đã xong", đề nghị đang chạy ở "Đang xử lý"
  testWidgets('BF08_tachDangXuLy_vaDaXong', (tester) async {
    await pump(
      tester,
      backend([
        row('PENDING_APPROVAL'),
        {...row('APPLIED'), 'approvalRequestId': 3},
      ]),
    );
    expect(find.text('Đang xử lý (1)'), findsOneWidget);
    expect(find.text('Chờ Quản lý viện duyệt'), findsOneWidget);
    expect(find.textContaining('Đã áp dụng'), findsNothing);

    await tester.tap(find.text('Đã xong (1)'));
    await tester.pumpAndSettle();
    expect(find.textContaining('Đã áp dụng'), findsOneWidget);
    expect(find.text('Chờ Quản lý viện duyệt'), findsNothing);
  });

  // BF-08 bước 7: người đại diện hủy đề nghị của mình khi Nháp, Chờ duyệt; bắt buộc lý do, gửi kèm If-Match
  testWidgets('BF08_huyDeNghi_choDuyet_batBuocLyDo_guiIfMatch', (tester) async {
    final b = backend([row('PENDING_APPROVAL')])
      ..on(
        'GET',
        '/approval-requests/7',
        200,
        {
          'id': 7,
          'allowedCommands': ['cancel'],
        },
        {'etag': '"3"'},
      )
      ..on('POST', '/approval-requests/7/cancel', 200, {'id': 7, 'status': 'CANCELLED'});
    await pump(tester, b);

    await tester.tap(find.text('Hủy đề nghị'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Hủy đề nghị'));
    await tester.pumpAndSettle();
    expect(find.text('Nhập lý do hủy'), findsOneWidget);
    expect(b.calls('POST', '/approval-requests/7/cancel'), isEmpty);

    await tester.enterText(find.widgetWithText(TextField, 'Lý do hủy'), 'Gia đình đổi ý');
    await tester.tap(find.widgetWithText(FilledButton, 'Hủy đề nghị'));
    await tester.pumpAndSettle();

    final call = b.calls('POST', '/approval-requests/7/cancel').single;
    expect(jsonDecode(call.body), {'reason': 'Gia đình đổi ý'});
    expect(call.headers['If-Match'], '"3"');
    expect(find.text('Đã hủy đề nghị'), findsOneWidget);
  });

  // Q-564: đổi mức chờ Bác sĩ đánh giá lại; Bác sĩ đánh giá khác thì gia đình tiếp tục hoặc hủy
  Map<String, dynamic> careLevelRow(String review) => {
    ...row('DRAFT'),
    'changeTypes': ['CARE_LEVEL'],
    'newValue': {'careLevel': 'SPECIAL'},
    'careLevelReview': review,
    'assessedCareLevel': {'assessmentId': 91, 'careLevel': 'REGULAR'},
  };

  testWidgets('Q564_choBacSiDanhGiaLai_khongCoNutTiepTuc', (tester) async {
    final b = backend([careLevelRow('AWAITING_ASSESSMENT')])
      ..on(
        'GET',
        '/approval-requests/7',
        200,
        {
          'id': 7,
          'allowedCommands': ['cancel'],
        },
        {'etag': '"2"'},
      );
    await pump(tester, b);
    expect(find.text('Chờ Bác sĩ đánh giá lại mức chăm sóc'), findsOneWidget);
    expect(find.text('Tiếp tục với mức đề nghị'), findsNothing);
    expect(find.text('Hủy đề nghị'), findsOneWidget);
  });

  testWidgets('Q564_bacSiDanhGiaKhac_giaDinhTiepTuc', (tester) async {
    final b = backend([careLevelRow('AWAITING_FAMILY_DECISION')])
      ..on(
        'GET',
        '/approval-requests/7',
        200,
        {
          'id': 7,
          'allowedCommands': ['cancel'],
        },
        {'etag': '"2"'},
      )
      ..on('POST', '/residency-change-requests/7/continue-after-assessment', 200, {...careLevelRow('CONTINUED')});
    await pump(tester, b);
    expect(find.text('Bác sĩ đánh giá mức Thường xuyên, khác mức gia đình đề nghị'), findsOneWidget);
    expect(find.text('Hủy đề nghị'), findsOneWidget);

    await tester.tap(find.text('Tiếp tục với mức đề nghị'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Tiếp tục'));
    await tester.pumpAndSettle();

    final call = b.calls('POST', '/residency-change-requests/7/continue-after-assessment').single;
    expect(call.headers['Idempotency-Key'], isNotEmpty);
    expect(find.text('Đã báo viện tiếp tục với mức đề nghị'), findsOneWidget);
  });

  testWidgets('BF08_khongCoQuyenHuy_khongHienNut_daDuyet_nhacLienHeHanhChinh', (tester) async {
    final b = backend([
      row('PENDING_APPROVAL'),
      {...row('APPROVED'), 'approvalRequestId': 8},
    ])..on('GET', '/approval-requests/7', 200, {'id': 7, 'allowedCommands': <String>[]}, {'etag': '"1"'});
    await pump(tester, b);
    expect(find.text('Hủy đề nghị'), findsNothing);
    expect(find.text('Muốn hủy, vui lòng liên hệ Hành chính của viện.'), findsOneWidget);
  });

  // Q-562 (D chốt 2026-12-19): yêu cầu Hành chính lập khi người nhà đến viện cũng hiện; chỉ phụ lục đã ký mới xem được
  testWidgets('Q562_lapTaiVien_daKy_xemPhuLucDaKy_chuaKyKhongCoNut', (tester) async {
    final png = Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 1, 2]);
    final b = backend([
      {
        'approvalRequestId': 12,
        'contractId': 31,
        'changeTypes': ['DURATION'],
        'newValue': {'endDate': '2027-06-30'},
        'requestedEffectiveDate': '2026-12-20',
        'status': 'APPROVED',
        'requestedAtFacility': true,
        'addendum': {'status': 'PENDING_EFFECTIVE', 'effectiveDate': '2026-12-20', 'addendumNo': 2, 'signedFileId': 77},
      },
      {
        'approvalRequestId': 13,
        'contractId': 31,
        'changeTypes': ['DURATION'],
        'newValue': {'endDate': '2027-07-30'},
        'requestedEffectiveDate': '2026-12-21',
        'status': 'APPROVED',
        'addendum': {'status': 'PENDING_SIGNATURE', 'effectiveDate': '2026-12-21'},
      },
    ])..onResponse('GET', '/files/77', (_) => http.Response.bytes(png, 200));
    final shared = <(Uint8List, String, String)>[];
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: Scaffold(
          body: ChangeRequestHistory(
            api: b.client(),
            residentId: 5,
            share: (bytes, name, mime) async => shared.add((bytes, name, mime)),
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();

    expect(find.text('Lập yêu cầu tại viện'), findsOneWidget);
    expect(find.text('Xem phụ lục đã ký'), findsOneWidget);
    final button = find.widgetWithText(OutlinedButton, 'Xem phụ lục đã ký');
    await tester.ensureVisible(button);
    await tester.pumpAndSettle();
    await tester.tap(button);
    await tester.pumpAndSettle();
    expect(b.calls('GET', '/files/77'), hasLength(1));
    expect(shared.single.$2, 'phu-luc-2.png');
    expect(shared.single.$3, 'image/png');
  });
}
