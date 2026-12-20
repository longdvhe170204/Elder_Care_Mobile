import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/staff/nutrition/shared_menu_screen.dart';

import '../../support/fake_backend.dart';

// 011 T062 (FR-028, Q-445), thiết kế lại 2026-11-29: nhân viên xem thực đơn chung đã công bố theo ngày trong tuần; bếp có
// thẻ thực đơn tuần sau dẫn vào phần lập (T062a).

Map<String, dynamic> day(String date, {String dish = 'Cá kho tộ', String time = '11:00'}) => {
  'date': date,
  'meals': [
    {
      'mealId': 1,
      'name': 'Bữa trưa',
      'expectedTime': time,
      'dishes': [
        {'id': 30, 'name': dish, 'description': 'Cá basa kho tộ', 'imageUrl': null},
      ],
    },
  ],
};

Future<void> open(WidgetTester tester, FakeBackend b, {DateTime? now}) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: SharedMenuScreen(api: b.client(), now: now ?? DateTime.utc(2026, 11, 25, 8)),
    ),
  );
  await tester.pumpAndSettle();
}

FakeBackend staff(List<Map<String, dynamic>> days) => FakeBackend()
  ..on('GET', '/menus/shared', 200, days)
  ..on('GET', '/me/permissions', 200, [
    {'function': 'DISH_MENU', 'operation': 'VIEW'},
  ]);

void main() {
  testWidgets('FR_028_familyCanReadNextWeek', (tester) async {
    const path = '/family-portal/residents/5/general';
    final b = FakeBackend()..on('GET', path, 200, {'menu': []});
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: SharedMenuScreen.family(api: b.client(), residentId: 5, now: DateTime.utc(2026, 11, 25)),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip('Tuần sau'));
    await tester.pumpAndSettle();
    expect(b.calls('GET', path).last.url.query, 'week=2026-11-30');
  });
  testWidgets('đọc cả tuần một lần, mặc định hôm nay: bữa, giờ, món, mô tả', (tester) async {
    final b = staff([day('2026-11-25')]);
    await open(tester, b);
    expect(b.calls('GET', '/menus/shared').single.url.query, 'from=2026-11-23&to=2026-11-29');
    expect(find.text('Bữa trưa'), findsOneWidget);
    expect(find.text('11:00'), findsOneWidget);
    expect(find.text('Cá kho tộ'), findsOneWidget);
    expect(find.text('Cá basa kho tộ'), findsOneWidget);
  });

  testWidgets('chọn ngày khác trong dải ngày thì hiện món của ngày đó', (tester) async {
    final b = staff([day('2026-11-25'), day('2026-11-26', dish: 'Bún riêu')]);
    await open(tester, b);
    await tester.tap(find.bySemanticsLabel('Thứ Năm, 26/11, có món'));
    await tester.pumpAndSettle();
    expect(find.text('Bún riêu'), findsOneWidget);
    expect(find.text('Cá kho tộ'), findsNothing);
    expect(b.calls('GET', '/menus/shared'), hasLength(1));
  });

  testWidgets('quay lại tuần trước xem thực đơn đã công bố, rồi về tuần này', (tester) async {
    final b = FakeBackend()
      ..onRequest(
        'GET',
        '/menus/shared',
        (r) =>
            r.url.queryParameters['from'] == '2026-11-16' ? [day('2026-11-18', dish: 'Bún riêu')] : [day('2026-11-25')],
      )
      ..on('GET', '/me/permissions', 200, const []);
    await open(tester, b);
    expect(find.text('Tuần này'), findsNothing);
    await tester.tap(find.byTooltip('Tuần trước'));
    await tester.pumpAndSettle();
    expect(b.calls('GET', '/menus/shared').last.url.query, 'from=2026-11-16&to=2026-11-22');
    expect(find.textContaining('Tuần 16/11 → 22/11'), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Thứ Tư, 18/11, có món'));
    await tester.pumpAndSettle();
    expect(find.text('Bún riêu'), findsOneWidget);
    await tester.tap(find.text('Tuần này'));
    await tester.pumpAndSettle();
    expect(b.calls('GET', '/menus/shared').last.url.query, 'from=2026-11-23&to=2026-11-29');
    expect(find.text('Cá kho tộ'), findsOneWidget);
  });

  testWidgets('tuần sau cũng xem được', (tester) async {
    final b = staff([]);
    await open(tester, b);
    await tester.tap(find.byTooltip('Tuần sau'));
    await tester.pumpAndSettle();
    expect(b.calls('GET', '/menus/shared').last.url.query, 'from=2026-11-30&to=2026-12-06');
  });

  testWidgets('hôm nay: bữa đã qua giờ ghi Đã qua, bữa kế tiếp ghi Sắp tới', (tester) async {
    final b = staff([
      {
        'date': '2026-11-25',
        'meals': [
          {'mealId': 2, 'name': 'Bữa sáng', 'expectedTime': '06:30', 'dishes': const []},
          {'mealId': 1, 'name': 'Bữa trưa', 'expectedTime': '11:00', 'dishes': const []},
        ],
      },
    ]);
    await open(tester, b);
    expect(find.text('Đã qua'), findsOneWidget);
    expect(find.text('Sắp tới'), findsOneWidget);
  });

  testWidgets('ngày chưa có thực đơn công bố thì báo rỗng', (tester) async {
    final b = staff([]);
    await open(tester, b);
    expect(find.text('Chưa có thực đơn công bố cho ngày này.'), findsOneWidget);
  });

  testWidgets('không có quyền lập thì không có thẻ thực đơn tuần', (tester) async {
    final b = staff([day('2026-11-25')]);
    await open(tester, b);
    expect(find.textContaining('Thực đơn tuần 30/11'), findsNothing);
    expect(b.calls('GET', '/menus'), isEmpty);
  });

  testWidgets('bếp: tuần sau chưa lập thì thẻ mời tạo', (tester) async {
    final b = FakeBackend()
      ..on('GET', '/menus/shared', 200, [])
      ..on('GET', '/menus', 200, [])
      ..on('GET', '/me/permissions', 200, [
        {'function': 'DISH_MENU', 'operation': 'CREATE'},
      ]);
    await open(tester, b);
    expect(b.calls('GET', '/menus').single.url.queryParameters['week'], '2026-11-30');
    expect(find.text('Thực đơn tuần 30/11 → 06/12'), findsOneWidget);
    expect(find.text('Chưa lập · bấm để tạo'), findsOneWidget);
    expect(find.text('Tất cả thực đơn tuần'), findsOneWidget);
  });

  testWidgets('bếp: tuần sau đang chờ duyệt thì thẻ ghi trạng thái', (tester) async {
    final b = FakeBackend()
      ..on('GET', '/menus/shared', 200, [])
      ..on('GET', '/menus', 200, [
        {'id': 8, 'weekStart': '2026-11-23', 'status': 'CANCELLED', 'version': 1},
        {
          'id': 9,
          'weekStart': '2026-11-30',
          'status': 'PENDING_PUBLICATION',
          'submittedAt': '2026-11-25T04:35:00Z',
          'version': 2,
        },
      ])
      ..on('GET', '/me/permissions', 200, [
        {'function': 'DISH_MENU', 'operation': 'CREATE'},
      ]);
    await open(tester, b);
    expect(find.text('Chờ Bác sĩ duyệt · gửi 11:35 25/11'), findsOneWidget);
  });
}
