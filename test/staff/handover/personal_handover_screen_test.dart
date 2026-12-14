import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:mobile/common/api/api_client.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/staff/handover/personal_handover_screen.dart';

import '../../support/fake_backend.dart';

// Q-467: bàn giao việc còn lại giữa ca; một nút giao, người nhận bấm Nhận một lần lấy cả gói, lỗi hiện điều kiện thiếu.

Future<void> pumpScreen(WidgetTester tester, FakeBackend backend, {ApiClient? api, ThemeData? theme}) async {
  tester.view.physicalSize = const Size(800, 2000);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(
    MaterialApp(
      theme: theme ?? AppTheme.light(),
      home: Scaffold(body: PersonalHandoverScreen(api: api ?? backend.client())),
    ),
  );
  await tester.pumpAndSettle();
}

class _PendingApi extends ApiClient {
  _PendingApi(this.delegate, this.pending) : super(baseUrl: delegate.baseUrl);

  final ApiClient delegate;
  final Future<void> pending;

  @override
  Future<List<dynamic>> getList(String path) => delegate.getList(path);

  @override
  Future<Map<String, dynamic>?> post(String path, Map<String, dynamic> body, {Map<String, String>? headers}) async {
    await pending;
    return delegate.post(path, body, headers: headers);
  }
}

Map<String, dynamic> bundle({required bool mine}) => {
  'key': '9005-1-1700000000000',
  'fromStaffId': 9005,
  'fromName': 'Hoàng Thị Dung',
  'shiftId': 1,
  'floorAreaId': 9001,
  'givenAt': '2026-11-30T07:10:00Z',
  'mine': mine,
  'status': mine ? 'PENDING_APPROVAL' : 'APPROVED',
  if (!mine) 'assignedName': 'Trần Thu Hà',
  'allowedCommands': [mine ? 'cancel' : 'receive'],
  'recipients': <Map<String, dynamic>>[],
  'items': [
    {'type': 'CARE_TASK', 'id': 11, 'title': 'Đo huyết áp', 'status': 'DUE'},
    {'type': 'INCIDENT', 'id': 1, 'title': 'Sự cố #1 · Ăn kém', 'status': 'MONITORING'},
  ],
};

void main() {
  late FakeBackend backend;
  setUp(() {
    backend = FakeBackend()
      ..on('GET', '/me/shifts', 200, [
        {
          'id': 1,
          'status': 'IN_PROGRESS',
          'allowedCommands': ['createPersonalHandover'],
        },
      ]);
  });

  testWidgets('Q_467_giao_guiLenh', (tester) async {
    backend
      ..on('GET', '/personal-handovers', 200, [])
      ..on('POST', '/shifts/1/personal-handover', 201, bundle(mine: true));
    await pumpScreen(tester, backend);
    expect(find.text('Chờ bạn duyệt'), findsNothing);
    expect(find.text('Việc được giao cho bạn'), findsNothing);
    expect(find.text('Đơn cần xử lý'), findsNothing);
    await tester.tap(find.text('Bàn giao việc còn lại'));
    await tester.pumpAndSettle();
    expect(backend.calls('POST', '/shifts/1/personal-handover').single.headers['Idempotency-Key'], isNotEmpty);
    expect(find.text('Đã gửi đơn, chờ Trưởng tầng duyệt và chỉ định người nhận.'), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('Q_467_nhan_guiLenh', (tester) async {
    backend
      ..on('GET', '/personal-handovers', 200, [bundle(mine: false)])
      ..on('POST', '/personal-handovers/9005-1-1700000000000/receive', 200);
    await pumpScreen(tester, backend);
    expect(find.text('Hoàng Thị Dung bàn giao 2 việc'), findsOneWidget);
    expect(find.text('Việc được giao cho bạn'), findsOneWidget);
    expect(find.text('Chờ bạn duyệt'), findsNothing);
    expect(find.text('Sự cố #1 · Ăn kém'), findsOneWidget);
    expect(find.text('Chăm sóc'), findsOneWidget);
    expect(find.text('Sự cố'), findsOneWidget);
    expect(find.text('Đến hạn'), findsOneWidget);
    expect(find.text('Đang theo dõi'), findsOneWidget);
    expect(find.text('Lập lúc 30/11/2026 14:10'), findsOneWidget);
    expect(find.text('Người được chỉ định: Trần Thu Hà'), findsOneWidget);
    for (final step in ['Lập đơn', 'Duyệt', 'Nhận']) {
      expect(find.text(step), findsOneWidget);
    }
    await tester.tap(find.text('Nhận 2 việc'));
    await tester.pumpAndSettle();
    expect(backend.calls('POST', '/personal-handovers/9005-1-1700000000000/receive'), hasLength(1));
    expect(find.text('Đã nhận 2 việc từ Hoàng Thị Dung.'), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('Q_467_nhan_bi409_hienLyDo', (tester) async {
    backend
      ..on('GET', '/personal-handovers', 200, [bundle(mine: false)])
      ..on('POST', '/personal-handovers/9005-1-1700000000000/receive', 409, {
        'errorCode': 'CONDITION_NOT_MET',
        'detail': 'Điều kiện chưa thỏa',
        'unmetConditions': [
          {'code': 'Q-467', 'description': 'Người nhận phải cùng vai trò với người giao'},
        ],
      });
    await pumpScreen(tester, backend);
    await tester.tap(find.text('Nhận 2 việc'));
    await tester.pumpAndSettle();
    expect(find.text('Người nhận phải cùng vai trò với người giao'), findsOneWidget);
    expect(find.byType(SnackBar), findsOneWidget);
    await tester.tap(find.text('Nhận 2 việc'));
    await tester.pumpAndSettle();
    final calls = backend.calls('POST', '/personal-handovers/9005-1-1700000000000/receive');
    expect(calls, hasLength(2));
    expect(calls.first.headers['Idempotency-Key'], calls.last.headers['Idempotency-Key']);
  });

  testWidgets('Q476_truongTangDuyet_vaKhongNhanTruocDuyet', (tester) async {
    final pending = {
      ...bundle(mine: false),
      'status': 'PENDING_APPROVAL',
      'allowedCommands': ['approve'],
      'recipients': [
        {'staffId': 9008, 'fullName': '[Điều dưỡng nhận]', 'role': 'NURSING_STAFF'},
      ],
    };
    backend
      ..on('GET', '/personal-handovers', 200, [pending])
      ..on('POST', '/personal-handovers/9005-1-1700000000000/approve', 200);
    await pumpScreen(tester, backend);
    expect(find.text('Chờ bạn duyệt'), findsOneWidget);
    expect(find.text('Nhận 2 việc'), findsNothing);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Duyệt và chỉ định')).onPressed, isNull);
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('[Điều dưỡng nhận] · Điều dưỡng').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Duyệt và chỉ định'));
    await tester.pumpAndSettle();
    expect(backend.calls('POST', '/personal-handovers/9005-1-1700000000000/approve'), hasLength(1));
    final call = backend.calls('POST', '/personal-handovers/9005-1-1700000000000/approve').single;
    expect(jsonDecode(call.body), {'staffId': 9008});
    expect(call.headers['Idempotency-Key'], isNotEmpty);
    expect(backend.calls('POST', '/personal-handovers/9005-1-1700000000000/receive'), isEmpty);
  });

  testWidgets('Q476_nguoiGiaoDaHuy_duyetBiChan_taiLaiBoDonCu', (tester) async {
    final pending = {
      ...bundle(mine: false),
      'status': 'PENDING_APPROVAL',
      'allowedCommands': ['approve'],
      'recipients': [
        {'staffId': 9008, 'fullName': '[Điều dưỡng nhận]', 'role': 'NURSING_STAFF'},
      ],
    };
    backend
      ..on('GET', '/personal-handovers', 200, [pending])
      ..onResponse('POST', '/personal-handovers/9005-1-1700000000000/approve', (_) {
        backend.on('GET', '/personal-handovers', 200, []);
        return http.Response.bytes(
          utf8.encode(jsonEncode({'errorCode': 'CONDITION_NOT_MET', 'detail': 'Đơn đã nhận hoặc đã hủy'})),
          409,
          headers: {'content-type': 'application/problem+json'},
        );
      });
    await pumpScreen(tester, backend);
    await tester.tap(find.byType(DropdownButtonFormField<int>));
    await tester.pumpAndSettle();
    await tester.tap(find.text('[Điều dưỡng nhận] · Điều dưỡng').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Duyệt và chỉ định'));
    await tester.pumpAndSettle();
    expect(find.text('Đơn đã nhận hoặc đã hủy'), findsOneWidget);
    expect(find.text('Duyệt và chỉ định'), findsNothing);
  });

  testWidgets('Q476_donChoDuyet_oManHep_vaChuLon_khongTran', (tester) async {
    backend.on('GET', '/personal-handovers', 200, [
      {
        ...bundle(mine: false),
        'status': 'PENDING_APPROVAL',
        'allowedCommands': ['approve'],
        'recipients': [
          {'staffId': 9008, 'fullName': '[Điều dưỡng nhận]', 'role': 'NURSING_STAFF'},
        ],
      },
    ]);
    await pumpScreen(tester, backend);
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    tester.platformDispatcher.accessibilityFeaturesTestValue = const FakeAccessibilityFeatures(disableAnimations: true);
    addTearDown(tester.platformDispatcher.clearAccessibilityFeaturesTestValue);
    for (final size in [const Size(360, 900), const Size(375, 812), const Size(812, 375)]) {
      tester.view.physicalSize = size;
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.text('Duyệt và chỉ định'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull);
    }
    expect(find.text('Nhận 2 việc'), findsNothing);
  });

  testWidgets('Q_467_goiCuaToi_huy', (tester) async {
    backend
      ..on('GET', '/personal-handovers', 200, [bundle(mine: true)])
      ..on('DELETE', '/shifts/1/personal-handover', 204);
    await pumpScreen(tester, backend);
    tester.view.physicalSize = const Size(375, 812);
    await tester.pumpAndSettle();
    expect(find.text('Chờ Trưởng tầng duyệt'), findsOneWidget);
    expect(find.text('Người được chỉ định: Chưa chỉ định'), findsOneWidget);
    expect(find.text('Bàn giao việc còn lại'), findsNothing);
    await tester.tap(find.text('Hủy bàn giao'));
    await tester.pumpAndSettle();
    expect(backend.calls('DELETE', '/shifts/1/personal-handover'), hasLength(1));
    expect(find.byType(SnackBar), findsOneWidget);
  });

  testWidgets('Q_467_khongCoCa_hienTrangThaiTrong_vaKeoTaiLai', (tester) async {
    backend
      ..on('GET', '/me/shifts', 200, [])
      ..on('GET', '/personal-handovers', 200, []);
    await pumpScreen(tester, backend);
    tester.view.physicalSize = const Size(375, 812);
    await tester.pumpAndSettle();
    expect(find.text('Bạn không có ca đang diễn ra'), findsOneWidget);
    expect(find.text('Khi ca bắt đầu, bạn có thể lập đơn bàn giao việc còn lại tại đây.'), findsOneWidget);
    expect(find.text('Chờ bạn duyệt'), findsNothing);
    expect(find.text('Việc được giao cho bạn'), findsNothing);
    expect(find.widgetWithText(FilledButton, 'Bàn giao việc còn lại'), findsNothing);
    await tester.drag(find.byType(ListView), const Offset(0, 400));
    await tester.pumpAndSettle();
    expect(backend.calls('GET', '/personal-handovers'), hasLength(2));
  });

  testWidgets('Q476_tachNhom_vaTrangThaiTungLoai', (tester) async {
    backend.on('GET', '/personal-handovers', 200, [
      {
        ...bundle(mine: false),
        'key': 'pending',
        'status': 'PENDING_APPROVAL',
        'allowedCommands': ['approve'],
      },
      {
        ...bundle(mine: false),
        'items': [
          {'type': 'ALERT', 'id': 3, 'title': 'Gọi hỗ trợ', 'status': 'RECEIVED'},
        ],
      },
    ]);
    await pumpScreen(tester, backend);
    expect(find.text('Chờ bạn duyệt'), findsOneWidget);
    expect(find.text('Việc được giao cho bạn'), findsOneWidget);
    expect(find.text('Cảnh báo'), findsOneWidget);
    expect(find.text('Đã tiếp nhận'), findsOneWidget);
    expect(find.text('Nhận 1 việc'), findsOneWidget);
    expect(find.text('Chưa có người đủ điều kiện nhận. Kiểm tra lịch ca và chứng chỉ rồi tải lại.'), findsOneWidget);
  });

  testWidgets('Q_467_loiTaiDuLieu_hienSnackBar_vaThuLai', (tester) async {
    backend.on('GET', '/personal-handovers', 500, {'detail': 'Không tải được đơn bàn giao'});
    await pumpScreen(tester, backend);
    expect(find.byType(SnackBar), findsOneWidget);
    expect(find.text('Bạn không có ca đang diễn ra'), findsNothing);
    backend.on('GET', '/personal-handovers', 200, []);
    await tester.tap(find.widgetWithText(OutlinedButton, 'Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('Bàn giao việc còn lại'), findsOneWidget);
  });

  testWidgets('Q476_dangXuLy_khoaTatCaNut_vaKhongGuiLap', (tester) async {
    backend
      ..on('GET', '/personal-handovers', 200, [bundle(mine: false)])
      ..on('POST', '/personal-handovers/9005-1-1700000000000/receive', 200);
    final pending = Completer<void>();
    await pumpScreen(tester, backend, api: _PendingApi(backend.client(), pending.future));
    await tester.tap(find.text('Nhận 2 việc'));
    await tester.pump();
    for (final button in tester.widgetList<FilledButton>(find.byType(FilledButton))) {
      expect(button.onPressed, isNull);
    }
    expect(find.byType(LinearProgressIndicator), findsOneWidget);
    await tester.tap(find.text('Nhận 2 việc'));
    await tester.pump();
    pending.complete();
    await tester.pumpAndSettle();
    expect(backend.calls('POST', '/personal-handovers/9005-1-1700000000000/receive'), hasLength(1));
  });

  testWidgets('Q476_cheDoToi_cacViecCoNhanTrangThai', (tester) async {
    backend.on('GET', '/personal-handovers', 200, [bundle(mine: false)]);
    await pumpScreen(tester, backend, theme: AppTheme.dark());
    tester.view.physicalSize = const Size(375, 812);
    await tester.pumpAndSettle();
    await tester.ensureVisible(find.text('Nhận 2 việc'));
    await tester.pumpAndSettle();
    expect(find.text('Đến hạn'), findsOneWidget);
    expect(find.text('Đang theo dõi'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
