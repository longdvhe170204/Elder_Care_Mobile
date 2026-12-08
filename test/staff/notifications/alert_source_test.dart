import 'package:flutter_test/flutter_test.dart';

import '../../support/fake_backend.dart';
import 'staff_notifications_support.dart';

// Thông báo của cảnh báo (SOS, nút hỗ trợ): chi tiết thông báo có nút "Mở cảnh báo" tới thẳng cảnh báo để tiếp nhận, nhân
// viên không phải quay ra tìm trong danh sách.

void main() {
  late FakeBackend backend;

  setUp(() {
    backend = FakeBackend();
    final n = notification(
      id: 9,
      level: 'URGENT',
      title: 'Cảnh báo Khẩn cấp',
      sourceRecord: {'type': 'M05.ALERT', 'id': '70', 'canOpen': true},
    );
    backend
      ..on('GET', '/residents', 403, {'errorCode': 'PERMISSION_DENIED'})
      ..on('GET', '/me/call-reminders', 200, <Map<String, dynamic>>[])
      ..on('GET', '/me/notifications', 200, page([n], urgent: 1))
      ..on('GET', '/me/notifications/9', 200, n)
      ..on('GET', '/alerts/70', 404, {'errorCode': 'NOT_FOUND'});
  });

  testWidgets('alertNotification_hasOpenAlertButton_goesStraightToAlert', (tester) async {
    await pumpInbox(tester, backend.client());
    await tester.tap(find.text('Cảnh báo Khẩn cấp'));
    await tester.pumpAndSettle();

    expect(find.text('Mở cảnh báo'), findsOneWidget);
    await tester.tap(find.text('Mở cảnh báo'));
    await tester.pumpAndSettle();

    expect(backend.calls('GET', '/alerts/70'), isNotEmpty);
  });

  testWidgets('incidentNotification_hasOpenIncidentButton', (tester) async {
    backend
      ..on(
        'GET',
        '/me/notifications/9',
        200,
        notification(id: 9, title: 'Sự cố', sourceRecord: {'type': 'M05.INCIDENT', 'id': '2', 'canOpen': false}),
      )
      ..on('GET', '/incidents/2', 404, {'errorCode': 'NOT_FOUND'});
    await pumpInbox(tester, backend.client());
    await tester.tap(find.text('Cảnh báo Khẩn cấp'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Mở sự cố'));
    await tester.pump();
    await tester.pump(const Duration(seconds: 1));

    expect(find.text('Sự cố #2'), findsOneWidget);
  });

  testWidgets('otherNotification_noOpenAlertButton', (tester) async {
    backend.on('GET', '/me/notifications/9', 200, notification(id: 9, title: 'Việc khác'));
    await pumpInbox(tester, backend.client());
    await tester.tap(find.text('Cảnh báo Khẩn cấp'));
    await tester.pumpAndSettle();

    expect(find.text('Mở cảnh báo'), findsNothing);
  });
}
