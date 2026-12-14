import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/staff/residents/resident_diet_screen.dart';

import '../../support/fake_backend.dart';

// Q-523, BR-M08-14: Nhân viên chăm sóc xem chế độ ăn đang áp dụng trong hồ sơ để đối chiếu khi phục vụ; chỉ xem.
// GET /residents/{id}/diet-assignments, /nutrition/diets, /catalogs/allergens.

Future<void> pumpScreen(WidgetTester tester, FakeBackend backend) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: ResidentDietScreen(api: backend.client(), residentId: 7),
    ),
  );
  await tester.pumpAndSettle();
}

void main() {
  late FakeBackend backend;

  setUp(() {
    backend = FakeBackend();
    backend.on('GET', '/nutrition/diets', 200, [
      {'id': 1, 'name': 'Chế độ thường', 'restrictions': <int>[]},
      {
        'id': 2,
        'name': 'Đái tháo đường',
        'restrictions': [3],
      },
    ]);
    backend.on('GET', '/catalogs/allergens', 200, [
      {'id': 3, 'name': 'Đường'},
      {'id': 4, 'name': 'Hải sản'},
    ]);
  });

  testWidgets('Q_523_showsTheActiveDietWithTextureRestrictionsAndInstruction', (tester) async {
    backend.on('GET', '/residents/7/diet-assignments', 200, [
      {'dietId': 1, 'texture': 'REGULAR', 'status': 'DISCONTINUED'},
      {
        'dietId': 2,
        'texture': 'SOFT',
        'status': 'ACTIVE',
        'personalRestrictions': [4],
        'personalInstruction': 'Chia nhỏ bữa',
      },
    ]);
    await pumpScreen(tester, backend);

    expect(find.text('Đái tháo đường'), findsOneWidget);
    expect(find.text('Kết cấu: Mềm'), findsOneWidget);
    expect(find.text('Hạn chế: Đường, Hải sản'), findsOneWidget);
    expect(find.text('Hướng dẫn: Chia nhỏ bữa'), findsOneWidget);
    expect(find.text('Chế độ thường'), findsNothing);
  });

  testWidgets('Q_523_showsTheDefaultDietWhenNoneIsAssigned', (tester) async {
    backend.on('GET', '/residents/7/diet-assignments', 200, [
      {'dietId': 1, 'texture': 'REGULAR', 'isDefault': true},
    ]);
    await pumpScreen(tester, backend);

    expect(find.text('Chế độ thường'), findsOneWidget);
    expect(find.text('Chế độ mặc định của viện'), findsOneWidget);
    expect(find.text('Hạn chế: Không có'), findsOneWidget);
  });

  testWidgets('Q_523_offlineShowsTheErrorAndRetryLoadsAgain', (tester) async {
    backend.on('GET', '/residents/7/diet-assignments', 200, [
      {'dietId': 1, 'texture': 'PUREED', 'status': 'ACTIVE'},
    ]);
    backend.down = true;
    await pumpScreen(tester, backend);
    expect(find.text('Thử lại'), findsOneWidget);

    backend.down = false;
    await tester.tap(find.text('Thử lại'));
    await tester.pumpAndSettle();
    expect(find.text('Kết cấu: Xay nhuyễn'), findsOneWidget);
  });
}
