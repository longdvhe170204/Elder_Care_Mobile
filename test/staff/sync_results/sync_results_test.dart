import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/app.dart';
import 'package:mobile/common/auth/secure_store.dart';
import 'package:mobile/common/auth/session_controller.dart';
import 'package:mobile/common/offline/offline_queue.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/staff/sync_results/sync_results_screen.dart';

import '../../support/fake_backend.dart';

// 002 T060 (tên logic ket_qua_dong_bo_test; BR-M15-20, constitution XV; DESIGN.md 15.5): app hiển thị kết quả từng
// bản ghi sau đồng bộ; mất mạng thì dải báo ngoại tuyến; tài khoản không còn Hoạt động thì kết thúc phiên.

/// Nhân viên đã đăng nhập, hai bản ghi chờ đồng bộ; trả khóa của hai bản ghi.
Future<List<String>> pumpStaff(
  WidgetTester tester,
  FakeBackend backend,
  MemoryStore store, {
  bool showSyncResults = true,
}) async {
  backend.on('GET', '/me', 200, user('STAFF'));
  store.values[SessionController.tokenKey] = 'staff-1';
  final s = session(backend, store, FakeBiometric(available: false));
  await s.start();
  final queue = memoryQueue(s);
  final keys = await tester.runAsync(
    () async => [
      await queue.enqueue(accountId: 7, recordType: 'M07.KET_QUA_LIEU', content: {'a': 1}),
      await queue.enqueue(accountId: 7, recordType: 'M07.KET_QUA_LIEU', content: {'a': 2}),
    ],
  );
  if (showSyncResults) {
    await pumpSyncResults(tester, s, queue);
  } else {
    await tester.pumpWidget(ElderCareApp(session: s, queue: queue));
    await settle(tester);
  }
  return keys!;
}

Future<void> pumpSyncResults(WidgetTester tester, SessionController session, OfflineQueue queue) async {
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.light(),
      home: Scaffold(
        body: SyncResultsScreen(queue: queue, session: session),
      ),
    ),
  );
  await settle(tester);
}

/// Chờ truy vấn SQLite (chạy ngoài đồng hồ giả của test) rồi vẽ lại.
Future<void> settle(WidgetTester tester) async {
  await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
  await tester.pumpAndSettle();
}

Future<void> syncNow(WidgetTester tester) async {
  await tester.tap(find.text('Đồng bộ ngay'));
  await settle(tester);
  await settle(tester);
}

void main() {
  late FakeBackend backend;
  late MemoryStore store;

  setUp(() {
    backend = FakeBackend();
    store = MemoryStore();
  });

  testWidgets('BR_M15_20_dongBo_hienKetQuaTungBanGhi_kemLyDoTuChoi', (tester) async {
    final keys = await pumpStaff(tester, backend, store);
    backend.on('POST', '/sync', 200, {
      'sessionEnded': false,
      'results': [
        {'idempotencyKey': keys[0], 'result': 'ACCEPTED'},
        {'idempotencyKey': keys[1], 'result': 'REJECTED', 'reason': 'Không còn phân công'},
      ],
    });
    expect(find.text('Chưa đồng bộ: 2 bản ghi'), findsOneWidget);

    await syncNow(tester);

    expect(find.text('Chưa đồng bộ: 0 bản ghi'), findsOneWidget);
    expect(find.text('Đã nhận'), findsOneWidget);
    expect(find.text('Bị từ chối'), findsOneWidget);
    expect(find.text('Lý do: Không còn phân công'), findsOneWidget);
    expect(find.text('Kết quả liều thuốc'), findsNWidgets(2));
  });

  testWidgets('T040_ketQuaCongViecBiTuChoi_moBanGhiDeDinhChinhHoacPhatSinh', (tester) async {
    backend.on('GET', '/me', 200, user('STAFF'));
    store.values[SessionController.tokenKey] = 'staff-1';
    final s = session(backend, store, FakeBiometric(available: false));
    await s.start();
    final queue = memoryQueue(s);
    final key = await tester.runAsync(
      () => queue.enqueue(
        accountId: 7,
        recordType: 'M04.CARE_TASK_RESULT',
        content: {
          'taskId': 41,
          'action': 'RECORD',
          'recording': {'numericValue': 200},
        },
      ),
    );
    await pumpSyncResults(tester, s, queue);
    backend.on('POST', '/sync', 200, {
      'sessionEnded': false,
      'results': [
        {'idempotencyKey': key, 'result': 'REJECTED', 'reason': 'Công việc đã được đóng'},
      ],
    });
    backend.on('GET', '/care-tasks/41', 200, {'id': 41, 'residentId': 9, 'taskType': 'Uống nước', 'taskTypeId': 3});

    await syncNow(tester);
    expect(find.text('Kết quả công việc chăm sóc'), findsOneWidget);
    await tester.tap(find.text('Mở bản ghi'));
    await settle(tester);

    expect(find.text('Bản ghi bị từ chối'), findsOneWidget);
    expect(find.text('Chuyển thành Ghi nhận phát sinh'), findsOneWidget);
  });

  testWidgets('15_5_matMang_hienDaiNgoaiTuyen_banGhiGiuNguyen', (tester) async {
    await pumpStaff(tester, backend, store);
    backend.down = true;

    await syncNow(tester);

    expect(find.text('Đang ngoại tuyến. Bản ghi sẽ đồng bộ khi có mạng.'), findsOneWidget);
    expect(find.text('Chưa đồng bộ: 2 bản ghi'), findsOneWidget);
  });

  testWidgets('FR_013_taiKhoanKhongConHoatDong_ketThucPhien', (tester) async {
    backend.on('POST', '/sync', 200, {'sessionEnded': true, 'results': <Object>[]});

    await pumpStaff(tester, backend, store, showSyncResults: false);

    expect(find.textContaining('phiên đã kết thúc'), findsOneWidget);
    expect(store.values[SessionController.tokenKey], isNull);
  });
}
