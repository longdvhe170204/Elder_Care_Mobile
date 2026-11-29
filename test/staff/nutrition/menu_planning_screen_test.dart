import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/staff/nutrition/menu_planning_screen.dart';

import '../../support/fake_backend.dart';

// 011 T062a (US3, FR-023 → FR-025a, FR-029; Q-454): Nhân viên bếp lập thực đơn tuần trên app, trực tuyến: tạo Nháp (tùy chọn
// sao chép tuần trước), xếp món theo ngày, bữa, xem số suất và dị ứng, gửi duyệt, rút lại, hủy. Công bố vẫn ở web.

const meals = [
  {'id': 1, 'code': 'LUNCH', 'name': 'Bữa trưa', 'sortOrder': 2, 'status': 'ACTIVE'},
  {'id': 2, 'code': 'BREAKFAST', 'name': 'Bữa sáng', 'sortOrder': 1, 'status': 'ACTIVE'},
];
const dishes = [
  {'id': 30, 'name': 'Cá kho tộ', 'status': 'ACTIVE'},
  {'id': 31, 'name': 'Cháo gà', 'status': 'ACTIVE'},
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
}) => {
  ...summary(id, status),
  'content': {'dishes': rows},
  'dishesToReplace': const [],
  'returnReason': returnReason,
};

FakeBackend backend() => FakeBackend()
  ..on('GET', '/nutrition/meals', 200, meals)
  ..on('GET', '/nutrition/dishes', 200, dishes);

Future<void> open(WidgetTester tester, FakeBackend b) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: MenuPlanningScreen(api: b.client(), today: DateTime.utc(2026, 11, 25)),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> openDetail(WidgetTester tester, FakeBackend b, Map<String, dynamic> menu) async {
  b
    ..on('GET', '/menus', 200, [summary(menu['id'] as int, menu['status'] as String)])
    ..on('GET', '/menus/${menu['id']}', 200, menu, {'etag': '"3"'});
  await open(tester, b);
  await tester.tap(find.text('Thực đơn tuần 23/11/2026'));
  await tester.pumpAndSettle();
}

/// Nút có nhãn trợ năng riêng (ngày, bữa): cuộn tới rồi bấm.
Future<void> tapLabelled(WidgetTester tester, String label) async {
  final button = find.byWidgetPredicate((w) => w is Semantics && w.properties.label == label);
  await tester.ensureVisible(button);
  await tester.pumpAndSettle();
  await tester.tap(button);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('danh sách theo tuần hiện tại, có trạng thái; chuyển sang tuần sau', (tester) async {
    final b = backend()..on('GET', '/menus', 200, [summary(7, 'DRAFT')]);
    await open(tester, b);
    expect(b.calls('GET', '/menus').single.url.queryParameters['week'], '2026-11-23');
    expect(find.text('Thực đơn tuần 23/11/2026'), findsOneWidget);
    expect(find.text('Nháp'), findsOneWidget);
    await tester.tap(find.text('Tuần sau'));
    await tester.pumpAndSettle();
    expect(b.calls('GET', '/menus').last.url.queryParameters['week'], '2026-11-30');
  });

  testWidgets('tạo thực đơn tuần sao chép từ tuần trước', (tester) async {
    final b = backend()
      ..onRequest(
        'GET',
        '/menus',
        (r) => r.url.queryParameters['week'] == '2026-11-16' ? [summary(5, 'APPLIED', week: '2026-11-16')] : [],
      )
      ..on('POST', '/menus', 201);
    await open(tester, b);
    await tester.tap(find.text('Tạo thực đơn tuần'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tuần 16/11/2026, Đã áp dụng'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Tạo thực đơn'));
    await tester.pumpAndSettle();
    final post = b.calls('POST', '/menus').single;
    expect(jsonDecode(post.body), {'weekStart': '2026-11-23', 'copyFromId': 5});
    expect(post.headers['Idempotency-Key'], isNotEmpty);
    expect(find.text('Đã tạo thực đơn Nháp.'), findsOneWidget);
  });

  testWidgets('Nháp: gửi duyệt kèm khóa chống lặp', (tester) async {
    final b = backend()..on('POST', '/menus/7/submit', 200);
    await openDetail(tester, b, detail(7, 'DRAFT'));
    expect(find.text('Rút lại'), findsNothing);
    await tester.tap(find.text('Gửi duyệt'));
    await tester.pumpAndSettle();
    expect(b.calls('POST', '/menus/7/submit').single.headers['Idempotency-Key'], isNotEmpty);
    expect(find.text('Gửi duyệt: xong.'), findsOneWidget);
  });

  testWidgets('gửi duyệt bị chặn thì hiện câu backend trả', (tester) async {
    final b = backend()
      ..on('POST', '/menus/7/submit', 409, {'status': 409, 'detail': 'Món Cá kho tộ không còn Hiệu lực'});
    await openDetail(tester, b, detail(7, 'DRAFT'));
    await tester.tap(find.text('Gửi duyệt'));
    await tester.pumpAndSettle();
    expect(find.text('Món Cá kho tộ không còn Hiệu lực'), findsOneWidget);
  });

  testWidgets('hủy thực đơn bắt buộc lý do', (tester) async {
    final b = backend()..on('POST', '/menus/7/cancel', 200);
    await openDetail(tester, b, detail(7, 'DRAFT'));
    await tester.tap(find.text('Hủy thực đơn…'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Hủy thực đơn'));
    await tester.pumpAndSettle();
    expect(find.text('Nhập lý do'), findsOneWidget);
    expect(b.calls('POST', '/menus/7/cancel'), isEmpty);
    await tester.enterText(find.byType(TextField), 'Lập nhầm tuần');
    await tester.tap(find.text('Hủy thực đơn'));
    await tester.pumpAndSettle();
    expect(jsonDecode(b.calls('POST', '/menus/7/cancel').single.body), {'reason': 'Lập nhầm tuần'});
  });

  testWidgets('Chờ duyệt: chỉ rút lại; không có công bố trên app', (tester) async {
    final b = backend()..on('POST', '/menus/7/withdraw', 200);
    await openDetail(tester, b, detail(7, 'PENDING_PUBLICATION'));
    expect(find.text('Gửi duyệt'), findsNothing);
    expect(find.text('Công bố thực đơn'), findsNothing);
    await tester.tap(find.text('Rút lại'));
    await tester.pumpAndSettle();
    expect(b.calls('POST', '/menus/7/withdraw'), hasLength(1));
  });

  testWidgets('Nháp bị trả lại thì hiện lý do trả lại', (tester) async {
    final b = backend();
    await openDetail(tester, b, detail(7, 'DRAFT', returnReason: 'Thiếu món chay'));
    expect(find.text('Thiếu món chay'), findsOneWidget);
  });

  testWidgets('sửa nội dung: thêm món cho ngày, bữa rồi lưu với If-Match', (tester) async {
    final b = backend()..on('PUT', '/menus/7', 200);
    await openDetail(
      tester,
      b,
      detail(
        7,
        'DRAFT',
        rows: [
          {'date': '2026-11-23', 'mealId': 2, 'dishId': 31},
        ],
      ),
    );
    await tester.tap(find.text('Sửa nội dung'));
    await tester.pumpAndSettle();
    expect(find.text('Cháo gà'), findsOneWidget);
    await tapLabelled(tester, 'Thêm món Thứ Hai, 23/11, Bữa trưa');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Cá kho tộ').last);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu nội dung'));
    await tester.pumpAndSettle();
    final put = b.calls('PUT', '/menus/7').single;
    expect(put.headers['If-Match'], '"3"');
    expect(put.headers['Idempotency-Key'], isNotEmpty);
    expect(jsonDecode(put.body), {
      'dishes': [
        {'date': '2026-11-23', 'mealId': 2, 'dishId': 31},
        {'date': '2026-11-23', 'mealId': 1, 'dishId': 30},
      ],
    });
  });

  testWidgets('bỏ món rồi lưu', (tester) async {
    final b = backend()..on('PUT', '/menus/7', 200);
    await openDetail(
      tester,
      b,
      detail(
        7,
        'DRAFT',
        rows: [
          {'date': '2026-11-23', 'mealId': 2, 'dishId': 31},
        ],
      ),
    );
    await tester.tap(find.text('Sửa nội dung'));
    await tester.pumpAndSettle();
    await tapLabelled(tester, 'Bỏ Cháo gà, Thứ Hai, 23/11, Bữa sáng');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lưu nội dung'));
    await tester.pumpAndSettle();
    expect(jsonDecode(b.calls('PUT', '/menus/7').single.body), {'dishes': []});
  });

  testWidgets('Chờ duyệt: nội dung chỉ xem, không có nút lưu', (tester) async {
    final b = backend();
    await openDetail(tester, b, detail(7, 'PENDING_PUBLICATION'));
    await tester.tap(find.text('Xem nội dung'));
    await tester.pumpAndSettle();
    expect(find.text('Lưu nội dung'), findsNothing);
    expect(find.bySemanticsLabel(RegExp('^Thêm món')), findsNothing);
  });

  testWidgets('số suất và dị ứng theo ngày, bữa', (tester) async {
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
    await openDetail(tester, b, detail(7, 'DRAFT'));
    await tester.tap(find.text('Số suất và dị ứng'));
    await tester.pumpAndSettle();
    expect(find.text('Người cao tuổi 40 · Người thân 2 · Nhân viên 5'), findsOneWidget);
    expect(find.text('Hải sản: 3 người'), findsOneWidget);
  });
}
