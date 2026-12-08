import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';
import 'package:mobile/common/auth/secure_store.dart';
import 'package:mobile/common/auth/session_controller.dart';

import '../../support/fake_backend.dart';

Future<void> pumpStaff(WidgetTester tester, FakeBackend backend) async {
  backend.on('GET', '/me', 200, user('STAFF'));
  final store = MemoryStore()..values[SessionController.tokenKey] = 'test-session';
  final current = session(backend, store, FakeBiometric(available: false));
  await current.start();
  await tester.pumpWidget(ElderCareApp(session: current, queue: memoryQueue(current)));
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('FR_054_handoversRequiresViewPermissionAndIsReachableFromHome', (tester) async {
    final backend = FakeBackend()
      ..on('GET', '/me/permissions', 200, [
        {'function': 'SHIFT_HANDOVER', 'operation': 'VIEW'},
      ])
      ..on('GET', '/me/shifts', 200, [])
      ..on('GET', '/staff', 200, [])
      ..on('GET', '/personal-handovers', 200, []);

    await pumpStaff(tester, backend);
    expect(find.byType(NavigationDestination), findsNWidgets(3));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Bàn giao việc còn lại'));
    await tester.pumpAndSettle();

    await tester.scrollUntilVisible(find.text('Bạn không có ca đang diễn ra'), 200);
    expect(find.text('Bạn không có ca đang diễn ra'), findsOneWidget);
    expect(find.text('Chờ bạn duyệt'), findsNothing);
    expect(find.text('Việc được giao cho bạn'), findsNothing);
    expect(backend.calls('GET', '/me/permissions').first.headers['Authorization'], 'Bearer test-session');
    expect(find.byType(NavigationBar), findsNothing);
    await tester.pageBack();
    await tester.pumpAndSettle();
    expect(tester.widget<NavigationBar>(find.byType(NavigationBar)).selectedIndex, 0);
    expect(tester.takeException(), isNull);
  });

  for (final grants in <List<Map<String, dynamic>>>[
    [],
    [
      {'function': 'SHIFT_HANDOVER', 'operation': 'CREATE'},
    ],
  ]) {
    testWidgets('FR_054_doesNotExposeHandoversWithoutView_$grants', (tester) async {
      final backend = FakeBackend()..on('GET', '/me/permissions', 200, grants);
      await pumpStaff(tester, backend);
      expect(find.text('Bàn giao việc còn lại'), findsNothing);
      await tester.pumpAndSettle();
      expect(find.text('Bàn giao việc còn lại'), findsNothing);
      expect(find.byType(NavigationDestination), findsNWidgets(3));
    });
  }

  testWidgets('FR_054_homeGridWorksAt200PercentTextOnNarrowPhone', (tester) async {
    tester.view.physicalSize = const Size(320, 1000);
    tester.view.devicePixelRatio = 1;
    tester.platformDispatcher.textScaleFactorTestValue = 2;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    addTearDown(tester.platformDispatcher.clearTextScaleFactorTestValue);
    final backend = FakeBackend()
      ..on('GET', '/me/permissions', 200, [
        {'function': 'SHIFT_HANDOVER', 'operation': 'VIEW'},
      ])
      ..on('GET', '/me/shifts', 200, [])
      ..on('GET', '/staff', 200, [])
      ..on('GET', '/personal-handovers', 200, []);

    await pumpStaff(tester, backend);
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    await tester.tap(find.text('Bàn giao việc còn lại'));
    await tester.pumpAndSettle();
    await tester.scrollUntilVisible(find.text('Bạn không có ca đang diễn ra'), 200);
    expect(find.text('Bạn không có ca đang diễn ra'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
