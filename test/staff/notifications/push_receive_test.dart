import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/auth/secure_store.dart';
import 'package:mobile/common/auth/session_controller.dart';
import 'package:mobile/common/notifications/push_coordinator.dart';
import 'package:mobile/common/offline/offline_queue.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/staff/staff_root.dart';

import '../../support/fake_backend.dart';
import '../../support/fake_push.dart';
import 'staff_notifications_support.dart';

// 009 T022 (tên logic nhan_day_test; US1; FR-016): nhận đẩy ở phần nhân viên: tab Thông báo mở đầu, huy hiệu số Khẩn cấp chưa
// xác nhận; đang ở tab khác có Khẩn cấp thì hiện dải báo; bấm thông báo thì sang tab Thông báo và mở đúng thông báo.

void main() {
  late FakeBackend backend;
  late FakePush fake;
  late PushCoordinator push;
  late SessionController s;
  late OfflineQueue queue;

  setUp(() {
    backend = FakeBackend();
    fake = FakePush();
    backend.on('GET', '/residents', 403, {'errorCode': 'PERMISSION_DENIED'});
    backend.on('GET', '/me/call-reminders', 200, <Map<String, dynamic>>[]);
    backend.on('GET', '/me/notifications', 200, page([notification()]));
    backend.on('GET', '/sync/results', 200, {'items': <Map<String, dynamic>>[]});
  });

  Future<void> pumpRoot(WidgetTester tester, {Duration? pollInterval}) async {
    await tester.runAsync(() async {
      push = await startedPush(backend, fake, 'STAFF');
      final store = MemoryStore();
      await store.write(SessionController.tokenKey, 'session-1');
      s = session(backend, store, FakeBiometric(available: false));
      await s.start();
      queue = memoryQueue(s);
    });
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.light(),
        home: StaffRoot(session: s, queue: queue, push: push, pollInterval: pollInterval),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> arrive(WidgetTester tester, String level) async {
    await tester.runAsync(() async {
      fake.received.add(level);
      await pumpEventQueue();
    });
    await tester.pumpAndSettle();
  }

  Future<void> toOtherTab(WidgetTester tester) async {
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Tài khoản')));
    await tester.pumpAndSettle();
  }

  Future<void> toInbox(WidgetTester tester) async {
    await tester.tap(find.descendant(of: find.byType(NavigationBar), matching: find.text('Thông báo')));
    await tester.pumpAndSettle();
  }

  testWidgets('T022_notificationsTab_opensInbox', (tester) async {
    await pumpRoot(tester);
    await toInbox(tester);

    expect(find.descendant(of: find.byType(AppBar), matching: find.text('Thông báo')), findsOneWidget);
    expect(find.text('Yêu cầu YC-2026-000050'), findsOneWidget);
  });

  testWidgets('T022_badge_countsUnacknowledgedUrgent', (tester) async {
    backend.on('GET', '/me/notifications', 200, page([notification(level: 'URGENT', title: 'Sự cố')], urgent: 1));
    await pumpRoot(tester);

    expect(find.descendant(of: find.byType(Badge), matching: find.text('1')), findsOneWidget);
  });

  testWidgets('FR_016_urgentOnOtherTab_showsBand_openGoesToInbox', (tester) async {
    await pumpRoot(tester);
    await toOtherTab(tester);

    await arrive(tester, 'URGENT');
    // Hộp thoại giữa màn hình để nhân viên thấy ngay; "Để sau" thì còn dải báo ở đầu màn
    expect(find.text('KHẨN CẤP'), findsOneWidget);
    await tester.tap(find.text('Để sau'));
    await tester.pumpAndSettle();
    expect(find.text('Có thông báo khẩn cấp mới'), findsOneWidget);

    await tapButton(tester, 'Mở hộp thông báo');

    expect(find.text('Có thông báo khẩn cấp mới'), findsNothing);
    expect(find.descendant(of: find.byType(AppBar), matching: find.text('Thông báo')), findsOneWidget);
  });

  testWidgets('FR_016_polling_newUrgent_showsDialogAndBand_withoutPush', (tester) async {
    await pumpRoot(tester, pollInterval: const Duration(seconds: 10));
    await toOtherTab(tester);
    expect(find.text('KHẨN CẤP'), findsNothing);

    backend.on(
      'GET',
      '/me/notifications',
      200,
      page([notification(id: 77, level: 'URGENT', title: 'Cụ Trịnh Thị Mận bấm SOS')], urgent: 1),
    );
    await tester.pump(const Duration(seconds: 10));
    await tester.runAsync(() => pumpEventQueue());
    await tester.pumpAndSettle();

    expect(find.text('KHẨN CẤP'), findsOneWidget);
    expect(find.text('Cụ Trịnh Thị Mận bấm SOS'), findsOneWidget);
    await tester.tap(find.text('Để sau'));
    await tester.pumpAndSettle();
    expect(find.text('Có thông báo khẩn cấp mới'), findsOneWidget);

    // Đã thấy rồi thì lần tải sau không hiện lại
    await tester.pump(const Duration(seconds: 10));
    await tester.runAsync(() => pumpEventQueue());
    await tester.pumpAndSettle();
    expect(find.text('KHẨN CẤP'), findsNothing);
  });

  testWidgets('FR_016_polling_urgentAlreadyThereAtStart_noDialog', (tester) async {
    backend.on(
      'GET',
      '/me/notifications',
      200,
      page([notification(id: 5, level: 'URGENT', title: 'Có sẵn')], urgent: 1),
    );
    await pumpRoot(tester, pollInterval: const Duration(seconds: 10));
    await tester.pump(const Duration(seconds: 10));
    await tester.runAsync(() => pumpEventQueue());
    await tester.pumpAndSettle();
    expect(find.text('KHẨN CẤP'), findsNothing);
  });

  testWidgets('FR_016_lowLevelOnOtherTab_noBand', (tester) async {
    await pumpRoot(tester);
    await toOtherTab(tester);

    await arrive(tester, 'LOW');

    expect(find.text('Có thông báo khẩn cấp mới'), findsNothing);
  });

  testWidgets('FR_016_urgentOnInboxTab_reloadsWithoutBand', (tester) async {
    await pumpRoot(tester);
    await toInbox(tester);
    backend.on(
      'GET',
      '/me/notifications',
      200,
      page([notification(id: 2, level: 'URGENT', title: 'Sự cố vừa tới')], urgent: 1),
    );

    await arrive(tester, 'URGENT');
    expect(find.text('KHẨN CẤP'), findsOneWidget);
    await tester.tap(find.text('Để sau'));
    await tester.pumpAndSettle();

    expect(find.text('Có thông báo khẩn cấp mới'), findsNothing);
    expect(find.text('Sự cố vừa tới'), findsOneWidget);
  });

  testWidgets('T022_tappedPushOnOtherTab_opensThatNotification', (tester) async {
    backend.on('GET', '/me/notifications/1', 200, notification());
    await pumpRoot(tester);
    await toOtherTab(tester);

    await tester.runAsync(() async {
      fake.opened.add(1);
      await pumpEventQueue();
    });
    await tester.pumpAndSettle();

    expect(backend.calls('GET', '/me/notifications/1'), hasLength(1));
    expect(find.text('Xem lần đầu'), findsOneWidget);
  });

  // App đã tắt hẳn: thông báo được bấm có trước khi màn dựng xong, nên không có sự kiện nào báo cho màn.
  testWidgets('T022_tappedPushLaunchesApp_opensThatNotification', (tester) async {
    fake.initial = 1;
    backend.on('GET', '/me/notifications/1', 200, notification());
    await pumpRoot(tester);

    expect(backend.calls('GET', '/me/notifications/1'), hasLength(1));
    expect(find.text('Xem lần đầu'), findsOneWidget);
  });
}
