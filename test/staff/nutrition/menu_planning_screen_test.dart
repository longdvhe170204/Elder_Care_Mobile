import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/staff/nutrition/menu_planning_screen.dart';

import '../../support/fake_backend.dart';

// 011 T062a (US3, FR-023 → FR-025a, FR-029; Q-454), thiết kế lại 2026-11-29: Nhân viên bếp lập thực đơn tuần trên app,
// trực tuyến: tạo Nháp (sao chép tuần trước hoặc bắt đầu trống), xếp món theo ngày, bữa, xem số suất và dị ứng, gửi duyệt,
// rút lại, hủy. Công bố vẫn ở web.

const meals = [
  {'id': 1, 'code': 'LUNCH', 'name': 'Bữa trưa', 'sortOrder': 2, 'expectedTime': '11:00', 'status': 'ACTIVE'},
  {'id': 2, 'code': 'BREAKFAST', 'name': 'Bữa sáng', 'sortOrder': 1, 'expectedTime': '06:30', 'status': 'ACTIVE'},
];
const dishes = [
  {'id': 30, 'name': 'Cá kho tộ', 'description': 'Cá basa kho nước dừa', 'status': 'ACTIVE'},
  {'id': 31, 'name': 'Cháo gà', 'status': 'ACTIVE'},
  {'id': 32, 'name': 'Canh bí đỏ nấu tôm', 'status': 'INACTIVE'},
];

Map<String, dynamic> summary(int id, String status, {String week = '2026-11-23'}) => {
  'id': id,
  'weekStart': week,
  'status': status,
  'version': 3,
};

Map<String, dynamic> detail(
  int id,
  String status, {
  List<Map<String, dynamic>> rows = const [],
  String? returnReason,
  String? submittedAt,
}) => {
  ...summary(id, status),
  'content': {'dishes': rows},
  'dishesToReplace': const [],
  'returnReason': returnReason,
  'submittedAt': submittedAt,
  'submittedBy': submittedAt == null ? null : 'Đỗ Thị Bích',
};

const breakfast = {'date': '2026-11-23', 'mealId': 2, 'dishId': 31};

FakeBackend backend() => FakeBackend()
  ..on('GET', '/nutrition/meals', 200, meals)
  ..on('GET', '/nutrition/dishes', 200, dishes);

Future<void> openList(WidgetTester tester, FakeBackend b) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: MenuPlanningScreen(api: b.client(), today: DateTime.utc(2026, 11, 25)),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> openWeek(
  WidgetTester tester,
  FakeBackend b,
  Map<String, dynamic> menu, {
  DishPhotoPicker? pickPhoto,
}) async {
  b.on('GET', '/menus/${menu['id']}', 200, menu, {'etag': '"3"'});
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: MenuWeekScreen(api: b.client(), id: menu['id'] as int, pickPhoto: pickPhoto),
    ),
  );
  await tester.pumpAndSettle();
}

/// Widget mang nhãn trợ năng [label].
Finder labelled(String label) => find.byWidgetPredicate((w) => w is Semantics && w.properties.label == label);

/// Nút có nhãn trợ năng riêng (ngày, bữa): cuộn tới rồi bấm.
Future<void> tapLabelled(WidgetTester tester, String label) async {
  final button = find.byWidgetPredicate((w) => w is Semantics && w.properties.label == label);
  await tester.scrollUntilVisible(button, 200, scrollable: find.byType(Scrollable).first);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

Future<void> tapText(WidgetTester tester, String text) async {
  final f = find.text(text).last;
  await tester.ensureVisible(f);
  await tester.pumpAndSettle();
  await tester.tap(f);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('danh sách theo tuần hiện tại, có trạng thái; chuyển sang tuần sau', (tester) async {
    final b = backend()..on('GET', '/menus', 200, [summary(7, 'DRAFT')]);
    await openList(tester, b);
    expect(b.calls('GET', '/menus').single.url.queryParameters['week'], '2026-11-23');
    expect(find.text('Thực đơn tuần 23/11/2026'), findsOneWidget);
    expect(find.text('Nháp'), findsOneWidget);
    await tester.tap(find.byTooltip('Tuần sau'));
    await tester.pumpAndSettle();
    expect(b.calls('GET', '/menus').last.url.queryParameters['week'], '2026-11-30');
  });

  testWidgets('tạo thực đơn sao chép tuần trước rồi mở thẳng màn xếp món', (tester) async {
    final b = backend()
      ..onRequest(
        'GET',
        '/menus',
        (r) => r.url.queryParameters['week'] == '2026-11-16' ? [summary(5, 'APPLIED', week: '2026-11-16')] : [],
      )
      ..on('POST', '/menus', 201, null, {'location': '/api/v1/menus/9'})
      ..on('GET', '/menus/9', 200, detail(9, 'DRAFT'), {'etag': '"1"'});
    await openList(tester, b);
    await tapText(tester, 'Tạo thực đơn tuần');
    expect(find.text('Sao chép thực đơn tuần 16/11'), findsOneWidget);
    await tapText(tester, 'Tạo thực đơn Nháp');
    final post = b.calls('POST', '/menus').single;
    expect(jsonDecode(post.body), {'weekStart': '2026-11-23', 'copyFromId': 5});
    expect(post.headers['Idempotency-Key'], isNotEmpty);
    expect(b.calls('GET', '/menus/9'), hasLength(1));
    expect(find.text('Đã xếp 0/14 bữa'), findsOneWidget);
  });

  testWidgets('tạo thực đơn bắt đầu trống thì không gửi copyFromId', (tester) async {
    final b = backend()
      ..onRequest(
        'GET',
        '/menus',
        (r) => r.url.queryParameters['week'] == '2026-11-16' ? [summary(5, 'APPLIED', week: '2026-11-16')] : [],
      )
      ..on('POST', '/menus', 201, null, {'location': '/api/v1/menus/9'})
      ..on('GET', '/menus/9', 200, detail(9, 'DRAFT'), {'etag': '"1"'});
    await openList(tester, b);
    await tapText(tester, 'Tạo thực đơn tuần');
    await tapText(tester, 'Bắt đầu trống');
    await tapText(tester, 'Tạo thực đơn Nháp');
    expect(jsonDecode(b.calls('POST', '/menus').single.body), {'weekStart': '2026-11-23'});
  });

  testWidgets('Nháp: tiến độ, món theo ngày đang chọn, bữa trống', (tester) async {
    final b = backend();
    await openWeek(tester, b, detail(7, 'DRAFT', rows: [breakfast]));
    expect(find.text('Đã xếp 1/14 bữa'), findsOneWidget);
    expect(find.text('Cháo gà'), findsOneWidget);
    expect(find.text('Chưa có món'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Thứ Ba, 24/11, chưa có món'));
    await tester.pumpAndSettle();
    expect(find.text('Cháo gà'), findsNothing);
  });

  testWidgets('thêm món qua sheet rồi Lưu nháp với If-Match', (tester) async {
    final b = backend()..on('PUT', '/menus/7', 200);
    await openWeek(tester, b, detail(7, 'DRAFT', rows: [breakfast]));
    await tapLabelled(tester, 'Thêm món Thứ Hai, 23/11, Bữa trưa');
    expect(find.text('Canh bí đỏ nấu tôm'), findsNothing);
    await tester.tap(find.byTooltip('Thêm Cá kho tộ'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Xong');
    expect(find.text('Có thay đổi chưa lưu'), findsOneWidget);
    await tapText(tester, 'Lưu nháp');
    final put = b.calls('PUT', '/menus/7').single;
    expect(put.headers['If-Match'], '"3"');
    expect(put.headers['Idempotency-Key'], isNotEmpty);
    expect(jsonDecode(put.body), {
      'dishes': [
        breakfast,
        {'date': '2026-11-23', 'mealId': 1, 'dishId': 30},
      ],
    });
  });

  testWidgets('bỏ món rồi lưu', (tester) async {
    final b = backend()..on('PUT', '/menus/7', 200);
    await openWeek(tester, b, detail(7, 'DRAFT', rows: [breakfast]));
    await tester.tap(find.byTooltip('Bỏ Cháo gà, Thứ Hai, 23/11, Bữa sáng'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Lưu nháp');
    expect(jsonDecode(b.calls('PUT', '/menus/7').single.body), {'dishes': []});
  });

  testWidgets('Gửi duyệt khi còn thay đổi: lưu trước rồi gửi', (tester) async {
    final b = backend()
      ..on('PUT', '/menus/7', 200)
      ..on('POST', '/menus/7/submit', 200);
    await openWeek(tester, b, detail(7, 'DRAFT', rows: [breakfast]));
    await tester.tap(find.byTooltip('Bỏ Cháo gà, Thứ Hai, 23/11, Bữa sáng'));
    await tester.pumpAndSettle();
    await tapText(tester, 'Gửi duyệt');
    final order = b.requests.where((r) => r.method != 'GET').map((r) => '${r.method} ${r.url.path}').toList();
    expect(order, ['PUT /api/v1/menus/7', 'POST /api/v1/menus/7/submit']);
    expect(b.calls('POST', '/menus/7/submit').single.headers['Idempotency-Key'], isNotEmpty);
  });

  testWidgets('gửi duyệt bị chặn thì hiện câu backend trả', (tester) async {
    final b = backend()
      ..on('POST', '/menus/7/submit', 409, {'status': 409, 'detail': 'Món Canh bí đỏ nấu tôm không còn Hiệu lực'});
    await openWeek(tester, b, detail(7, 'DRAFT', rows: [breakfast]));
    await tapText(tester, 'Gửi duyệt');
    expect(find.text('Món Canh bí đỏ nấu tôm không còn Hiệu lực'), findsOneWidget);
    expect(b.calls('PUT', '/menus/7'), isEmpty);
  });

  testWidgets('món không còn Hiệu lực: cảnh báo và nhãn Cần thay', (tester) async {
    final b = backend();
    await openWeek(
      tester,
      b,
      detail(
        7,
        'DRAFT',
        rows: [
          {'date': '2026-11-23', 'mealId': 1, 'dishId': 32},
        ],
      ),
    );
    expect(find.text('1 món không còn Hiệu lực'), findsOneWidget);
    await tester.scrollUntilVisible(find.text('Cần thay'), 200, scrollable: find.byType(Scrollable).first);
    expect(find.text('Cần thay'), findsOneWidget);
  });

  testWidgets('hủy thực đơn bắt buộc lý do', (tester) async {
    final b = backend()..on('POST', '/menus/7/cancel', 200);
    await openWeek(tester, b, detail(7, 'DRAFT'));
    await tester.tap(find.text('Hủy thực đơn…'));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(FilledButton, 'Hủy thực đơn'));
    await tester.pumpAndSettle();
    expect(find.text('Nhập lý do'), findsOneWidget);
    expect(b.calls('POST', '/menus/7/cancel'), isEmpty);
    await tester.enterText(find.byType(TextField), 'Lập nhầm tuần');
    await tester.tap(find.widgetWithText(FilledButton, 'Hủy thực đơn'));
    await tester.pumpAndSettle();
    expect(jsonDecode(b.calls('POST', '/menus/7/cancel').single.body), {'reason': 'Lập nhầm tuần'});
  });

  testWidgets('Chờ duyệt: chỉ xem, có Rút lại để sửa', (tester) async {
    final b = backend()..on('POST', '/menus/7/withdraw', 200);
    await openWeek(tester, b, detail(7, 'PENDING_PUBLICATION', rows: [breakfast], submittedAt: '2026-11-25T04:35:00Z'));
    expect(find.text('Đang chờ Quản lý viện duyệt'), findsOneWidget);
    expect(find.text('Gửi lúc 11:35 25/11/2026 · Đỗ Thị Bích'), findsOneWidget);
    expect(find.text('Gửi duyệt'), findsNothing);
    expect(find.text('Công bố thực đơn'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('^Thêm món')), findsNothing);
    await tapText(tester, 'Rút lại để sửa');
    expect(b.calls('POST', '/menus/7/withdraw'), hasLength(1));
  });

  testWidgets('Nháp bị trả lại thì hiện lý do của Quản lý viện', (tester) async {
    final b = backend();
    await openWeek(tester, b, detail(7, 'DRAFT', returnReason: 'Thiếu món chay'));
    expect(find.text('Quản lý viện trả lại'), findsOneWidget);
    expect(find.text('Thiếu món chay'), findsOneWidget);
  });

  testWidgets('số suất và dị ứng theo bữa của ngày đang chọn', (tester) async {
    final b = backend()
      ..on('GET', '/menus/7/pre-submit-info', 200, [
        {
          'date': '2026-11-23',
          'mealId': 1,
          'residentPortions': 40,
          'familyPortions': 2,
          'staffPortions': 5,
          'allergyCounts': [
            {'allergenId': 9, 'name': 'Hải sản', 'residentCount': 3},
          ],
        },
      ]);
    await openWeek(tester, b, detail(7, 'DRAFT'));
    await tapText(tester, 'Số suất và dị ứng');
    expect(find.text('47 suất'), findsOneWidget);
    expect(find.text('40'), findsOneWidget);
    expect(find.text('Hải sản · 3 người'), findsOneWidget);
  });

  testWidgets('sheet Thêm món: tải ảnh cho món chưa có ảnh (PUT multipart)', (tester) async {
    final b = backend()
      ..on('PUT', '/nutrition/dishes/30/image', 200, {
        'id': 30,
        'name': 'Cá kho tộ',
        'status': 'ACTIVE',
        'imageUrl': '/api/v1/files/77',
      });
    bool? usedCamera;
    await openWeek(
      tester,
      b,
      detail(7, 'DRAFT', rows: [breakfast]),
      pickPhoto: (camera) async {
        usedCamera = camera;
        return (const [1, 2, 3], 'ca.png');
      },
    );
    await tapLabelled(tester, 'Thêm món Thứ Hai, 23/11, Bữa trưa');
    await tester.tap(labelled('Thêm ảnh Cá kho tộ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chọn ảnh có sẵn'));
    await tester.pumpAndSettle();
    expect(usedCamera, isFalse);
    final put = b.calls('PUT', '/nutrition/dishes/30/image').single;
    expect(put.headers['Idempotency-Key'], isNotEmpty);
    expect(put.headers['content-type'], startsWith('multipart/form-data'));
    final body = latin1.decode(put.bodyBytes);
    expect(body, contains('name="file"; filename="ca.png"'));
    expect(body.toLowerCase(), contains('content-type: image/png'));
    expect(find.text('Đã cập nhật ảnh Cá kho tộ.'), findsOneWidget);
    expect(labelled('Đổi ảnh Cá kho tộ'), findsOneWidget);
  });

  testWidgets('tải ảnh bị từ chối thì hiện câu backend trả', (tester) async {
    final b = backend()
      ..on('PUT', '/nutrition/dishes/30/image', 422, {'status': 422, 'detail': 'Chỉ nhận ảnh JPEG hoặc PNG'});
    await openWeek(tester, b, detail(7, 'DRAFT'), pickPhoto: (_) async => (const [1, 2, 3], 'ca.jpg'));
    await tapLabelled(tester, 'Thêm món Thứ Hai, 23/11, Bữa trưa');
    await tester.tap(labelled('Thêm ảnh Cá kho tộ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chụp ảnh'));
    await tester.pumpAndSettle();
    expect(find.text('Chỉ nhận ảnh JPEG hoặc PNG'), findsOneWidget);
  });

  testWidgets('bỏ chọn ảnh thì không gửi gì', (tester) async {
    final b = backend();
    await openWeek(tester, b, detail(7, 'DRAFT'), pickPhoto: (_) async => null);
    await tapLabelled(tester, 'Thêm món Thứ Hai, 23/11, Bữa trưa');
    await tester.tap(labelled('Thêm ảnh Cá kho tộ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Chụp ảnh'));
    await tester.pumpAndSettle();
    expect(b.calls('PUT', '/nutrition/dishes/30/image'), isEmpty);
  });
}
