import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:mobile/common/auth/secure_store.dart';
import 'package:mobile/common/auth/session_controller.dart';
import 'package:mobile/common/theme/app_theme.dart';
import 'package:mobile/resident/sos/sos_button.dart';

import '../../support/fake_backend.dart';

// 012 T071, T074 (tên logic nut_sos_test; FR-085, quickstart K9 → K11; 007 FR-047d, FR-047f, FR-047h, FR-047j; DESIGN.md
// 15.6): chạm "Gọi người giúp" (nút nhỏ góc trên) mở màn SOS đỏ; "Bấm nhầm" không gửi; chạm nút to thì gửi
// bằng token thiết bị. Sau khi gửi: "Đã gửi…", "[họ tên] đang đến.", "[họ tên] đã tới." (hỏi lại mỗi 5 giây), sáu nút nơi
// đang ở, gửi vị trí khi backend yêu cầu và đã cho quyền. Không gửi được thì hiện số của viện đã lưu và 115, không xếp
// hàng gửi sau.

class FakeLocation implements SosLocationSource {
  FakeLocation({this.granted = true});

  bool granted;
  int asks = 0;

  @override
  Future<bool> requestPermission() async {
    asks++;
    return granted;
  }

  @override
  Future<SosPosition?> current() async =>
      SosPosition(latitude: 10.78, longitude: 106.7, accuracyMeters: 12, measuredAt: DateTime.utc(2026, 11, 6, 2));
}

Map<String, dynamic> status(String value, {String? receiver, bool sendLocation = false}) => {
  'pressId': 7,
  'alertId': 70,
  'status': value,
  'receiverName': receiver,
  'sendLocation': sendLocation,
  'locationIntervalSeconds': 10,
  'contacts': {'facilityPhone': '02838000001', 'emergencyNumber': '115'},
};

late FakeBackend backend;
late MemoryStore store;
late FakeLocation location;

Future<void> pumpButton(WidgetTester tester, {String? deviceToken = 'device-1'}) async {
  if (deviceToken != null) await store.write(SessionController.deviceTokenKey, deviceToken);
  await tester.pumpWidget(
    MaterialApp(
      theme: AppTheme.resident(Brightness.light),
      home: Scaffold(
        body: const SizedBox.shrink(),
        bottomNavigationBar: SosButton(api: backend.client(), store: store, location: location),
      ),
    ),
  );
  await tester.pumpAndSettle();
}

Future<void> press(WidgetTester tester) async {
  await tester.tap(find.text('SOS'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
  await tester.tap(find.text('GỌI NGƯỜI GIÚP'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> openSosScreen(WidgetTester tester) async {
  await tester.tap(find.text('SOS'));
  await tester.pump();
  await tester.pump(const Duration(milliseconds: 400));
}

Future<void> backHome(WidgetTester tester) async {
  // Màn đã gửi có nút "Đóng"; màn không gửi được có nút "Về màn Hôm nay"
  final back = find.text('Chưa gửi được.').evaluate().isNotEmpty ? find.text('Về màn Hôm nay') : find.text('Đóng');
  await tester.scrollUntilVisible(back, 200, scrollable: find.byType(Scrollable).first);
  await tester.ensureVisible(back);
  await tester.pump();
  await tester.tap(back);
}

void main() {
  setUp(() {
    backend = FakeBackend()
      ..on('POST', '/sos', 201, status('SENT'))
      ..on('GET', '/sos/current', 200, status('SENT'));
    store = MemoryStore();
    location = FakeLocation(granted: false);
    resetSosLocationAsked();
  });

  testWidgets('FR_085_mistakenPressSendsNothing', (tester) async {
    await pumpButton(tester);
    await openSosScreen(tester);
    expect(find.text('GỌI NGƯỜI GIÚP'), findsOneWidget);
    expect(find.text('Bấm nhầm, quay lại'), findsOneWidget);
    expect(backend.calls('POST', '/sos'), isEmpty, reason: 'mở màn đỏ chưa gửi');

    await tester.tap(find.text('Bấm nhầm, quay lại'));
    await tester.pumpAndSettle();
    expect(backend.calls('POST', '/sos'), isEmpty);
    expect(find.text('SOS'), findsOneWidget);
  });

  testWidgets('FR_085_redScreenFitsAtDoubleTextSize', (tester) async {
    tester.view.physicalSize = const Size(360, 640);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.resident(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          appBar: AppBar(
            actions: [SosButton(api: backend.client(), store: store, location: location)],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('SOS'));
    await tester.pumpAndSettle();
    expect(find.text('GỌI NGƯỜI GIÚP'), findsOneWidget);
    expect(find.text('Bấm nhầm, quay lại'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('FR_085_secondTapSendsNow_statusUpdates', (tester) async {
    await pumpButton(tester);
    await press(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    final post = backend.calls('POST', '/sos').single;
    expect(post.headers['X-Device-Token'], 'device-1');
    expect(post.headers['Idempotency-Key'], matches(RegExp(r'^[0-9a-f-]{36}$')));
    expect(find.text('Đã gửi. Nhân viên đang được báo.'), findsOneWidget);
    expect(await store.read(sosFacilityPhoneKey), '02838000001');

    backend.on('GET', '/sos/current', 200, status('RECEIVED', receiver: 'Phạm Thu Hà'));
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.text('Phạm Thu Hà đang đến.'), findsOneWidget);

    backend.on('GET', '/sos/current', 200, status('ARRIVED', receiver: 'Phạm Thu Hà'));
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    expect(find.text('Phạm Thu Hà đã tới.'), findsOneWidget);
    expect(find.text('Hủy'), findsNothing);

    await backHome(tester);
    await tester.pumpAndSettle();
  });

  Map<String, dynamic> spots() => {
    'ownFloorId': 9005,
    'ownRoomId': 204,
    'floors': [
      {
        'id': 9001,
        'name': 'Tầng 1',
        'buildingName': 'Nhà A',
        'rooms': [
          {'id': 101, 'name': 'Phòng 101'},
        ],
      },
      {
        'id': 9005,
        'name': 'Tầng 2',
        'buildingName': 'Nhà B',
        'rooms': [
          {'id': 203, 'name': 'Phòng B203'},
          {'id': 204, 'name': 'Phòng B204'},
        ],
      },
    ],
  };

  Future<void> sendAndLoadSpots(WidgetTester tester) async {
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    backend
      ..on('POST', '/sos/7/place', 204)
      ..on('GET', '/sos/floors', 200, spots());
    await pumpButton(tester);
    await press(tester);
    await tester.pump(const Duration(milliseconds: 100));
  }

  testWidgets('FR_047f_oneQuestion_sixTiles_ownFloorAutomatic_noFloorStep', (tester) async {
    await sendAndLoadSpots(tester);
    expect(backend.calls('POST', '/sos'), hasLength(1));

    // Một câu hỏi duy nhất, sáu ô lớn, không có bước chọn tầng, không có ô gõ chữ
    expect(find.text('Bạn đang ở đâu?'), findsOneWidget);
    expect(find.text('Bạn đang ở tầng nào?'), findsNothing);
    expect(find.byType(TextField), findsNothing, reason: 'cụ không phải gõ chữ');
    for (final place in ['Phòng tôi', 'Nhà vệ sinh', 'Hành lang', 'Phòng sinh hoạt chung', 'Ngoài sân', 'Chỗ khác']) {
      expect(find.text(place), findsOneWidget, reason: place);
    }
    expect(find.text('Tôi ở tầng khác'), findsOneWidget);

    // Chạm một ô: gửi nơi kèm tầng giường của cụ, xong
    await tester.tap(find.text('Hành lang'));
    await tester.pump();
    expect(jsonDecode(backend.calls('POST', '/sos/7/place').single.body), {'place': 'CORRIDOR', 'floorId': 9005});
    expect(find.text('Đã ghi: Hành lang, Tầng 2 · Nhà B', skipOffstage: false), findsOneWidget);
    await backHome(tester);
    await tester.pumpAndSettle();
  });

  testWidgets('FR_047f_ownRoomTile_sendsOwnRoomId', (tester) async {
    await sendAndLoadSpots(tester);
    await tester.tap(find.text('Phòng tôi'));
    await tester.pump();
    expect(jsonDecode(backend.calls('POST', '/sos/7/place').single.body), {
      'place': 'ROOM',
      'floorId': 9005,
      'roomId': 204,
    });
    expect(find.text('Đã ghi: Phòng B204, Tầng 2 · Nhà B', skipOffstage: false), findsOneWidget);
    await backHome(tester);
    await tester.pumpAndSettle();
  });

  testWidgets('FR_047f_otherFloor_onlyWhenAsked_thenFloorThenSpot', (tester) async {
    await sendAndLoadSpots(tester);
    await tester.tap(find.text('Tôi ở tầng khác'));
    await tester.pump();

    // Chỉ khi cụ bấm "Tôi ở tầng khác" mới hiện chọn tầng; tầng của cụ ở đầu
    expect(find.text('Bạn đang ở tầng nào?'), findsOneWidget);
    expect(
      tester.getTopLeft(find.text('Tầng 2 · Nhà B (tầng của bạn)')).dy,
      lessThan(tester.getTopLeft(find.text('Tầng 1 · Nhà A')).dy),
    );
    await tester.tap(find.text('Tầng 1 · Nhà A'));
    await tester.pump();
    expect(find.text('Ở chỗ nào, Tầng 1 · Nhà A?'), findsOneWidget);
    expect(find.text('Phòng 101'), findsOneWidget);

    // Quay lại ra danh sách tầng, chưa gửi gì; "Quay lại" nữa ra sáu ô
    await tester.tap(find.text('Chọn lại tầng'));
    await tester.pump();
    expect(find.text('Bạn đang ở tầng nào?'), findsOneWidget);
    expect(backend.calls('POST', '/sos/7/place'), isEmpty);
    await tester.tap(find.text('Quay lại'));
    await tester.pump();
    expect(find.text('Bạn đang ở đâu?'), findsOneWidget);

    await tester.tap(find.text('Tôi ở tầng khác'));
    await tester.pump();
    await tester.tap(find.text('Tầng 1 · Nhà A'));
    await tester.pump();
    await tester.tap(find.text('Hành lang'));
    await tester.pump();
    expect(jsonDecode(backend.calls('POST', '/sos/7/place').single.body), {'place': 'CORRIDOR', 'floorId': 9001});
    expect(find.text('Đã ghi: Hành lang, Tầng 1 · Nhà A', skipOffstage: false), findsOneWidget);
    await backHome(tester);
    await tester.pumpAndSettle();
  });

  testWidgets('FR_047f_otherFloor_unknownSpot_sendsFloorOnly', (tester) async {
    await sendAndLoadSpots(tester);
    await tester.tap(find.text('Tôi ở tầng khác'));
    await tester.pump();
    await tester.tap(find.text('Tầng 1 · Nhà A'));
    await tester.pump();
    await tester.tap(find.text('Không rõ'));
    await tester.pump();
    expect(jsonDecode(backend.calls('POST', '/sos/7/place').single.body), {'place': 'OTHER', 'floorId': 9001});
    expect(find.text('Đã ghi: Tầng 1 · Nhà A', skipOffstage: false), findsOneWidget);
    await backHome(tester);
    await tester.pumpAndSettle();
  });

  testWidgets('FR_047f_chooseAgain_backToSixTiles_overwritesPlace', (tester) async {
    await sendAndLoadSpots(tester);
    await tester.tap(find.text('Hành lang'));
    await tester.pump();
    expect(find.text('Đã ghi: Hành lang, Tầng 2 · Nhà B'), findsOneWidget);

    // Chọn nhầm: "Chọn lại nơi" ra lại sáu ô; chọn ô khác thì gửi lại
    await tester.tap(find.text('Chọn lại nơi'));
    await tester.pump();
    expect(find.text('Bạn đang ở đâu?'), findsOneWidget);
    await tester.tap(find.text('Nhà vệ sinh'));
    await tester.pump();

    final bodies = backend.calls('POST', '/sos/7/place').map((c) => jsonDecode(c.body)).toList();
    expect(bodies, [
      {'place': 'CORRIDOR', 'floorId': 9005},
      {'place': 'RESTROOM', 'floorId': 9005},
    ]);
    expect(find.text('Đã ghi: Nhà vệ sinh, Tầng 2 · Nhà B'), findsOneWidget);
    await backHome(tester);
    await tester.pumpAndSettle();
  });

  testWidgets('FR_047f_staffArrived_409_keepsSavedPlaceAndHidesChooseAgain', (tester) async {
    await sendAndLoadSpots(tester);
    await tester.tap(find.text('Hành lang'));
    await tester.pump();
    expect(find.text('Chọn lại nơi'), findsOneWidget);

    backend.on('POST', '/sos/7/place', 409, {'errorCode': 'ALREADY_PROCESSED'});
    await tester.tap(find.text('Chọn lại nơi'));
    await tester.pump();
    await tester.tap(find.text('Nhà vệ sinh'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Đã ghi: Hành lang, Tầng 2 · Nhà B'), findsOneWidget, reason: 'giữ nơi đã ghi trước đó');
    expect(find.text('Nhân viên đã tới nên không đổi nơi được nữa.'), findsOneWidget);
    expect(find.text('Chọn lại nơi'), findsNothing);
    await backHome(tester);
    await tester.pumpAndSettle();
  });

  testWidgets('FR_047f_placeScreen_fitsAtDoubleTextSize_noOverflow', (tester) async {
    tester.view.physicalSize = const Size(360, 2800);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    backend
      ..on('POST', '/sos/7/place', 204)
      ..on('GET', '/sos/floors', 200, spots());
    await store.write(SessionController.deviceTokenKey, 'device-1');
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.resident(Brightness.light),
        builder: (context, child) => MediaQuery(
          data: MediaQuery.of(context).copyWith(textScaler: const TextScaler.linear(2)),
          child: child!,
        ),
        home: Scaffold(
          appBar: AppBar(
            actions: [SosButton(api: backend.client(), store: store, location: location)],
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    await tester.tap(find.text('SOS'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('GỌI NGƯỜI GIÚP'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    await tester.pump(const Duration(milliseconds: 100));
    expect(find.text('Phòng sinh hoạt chung'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'sáu ô ở chữ 200% không tràn');
    await tester.tap(find.text('Tôi ở tầng khác'));
    await tester.pump();
    await tester.tap(find.text('Tầng 2 · Nhà B (tầng của bạn)'));
    await tester.pump();
    expect(find.text('Chọn lại tầng'), findsOneWidget);
    expect(tester.takeException(), isNull, reason: 'chữ 200% không tràn');
  });

  testWidgets('FR_047f_floorListUnavailable_fallsBackToSixPlaces', (tester) async {
    tester.view.physicalSize = const Size(800, 2600);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    backend
      ..on('POST', '/sos/7/place', 204)
      ..on('GET', '/sos/floors', 500, {'errorCode': 'X'});
    await pumpButton(tester);
    await press(tester);
    await tester.pump(const Duration(milliseconds: 100));
    for (final place in ['Phòng tôi', 'Nhà vệ sinh', 'Hành lang', 'Phòng sinh hoạt chung', 'Ngoài sân', 'Chỗ khác']) {
      expect(find.text(place), findsOneWidget, reason: place);
    }
    expect(find.text('Tôi ở tầng khác'), findsNothing, reason: 'không biết danh sách tầng thì không có lối chọn tầng');
    await tester.tap(find.text('Chỗ khác'));
    await tester.pump();
    expect(jsonDecode(backend.calls('POST', '/sos/7/place').single.body), {'place': 'OTHER'});
    await backHome(tester);
    await tester.pumpAndSettle();
  });

  testWidgets('BR_47_residentNeedsOnlyTwoTapsToSend_placeIsOptional', (tester) async {
    await sendAndLoadSpots(tester);
    // Mở màn đỏ rồi chạm nút trắng là đã gửi; câu hỏi nơi bỏ qua được và không có nút "Về màn Hôm nay" to
    expect(backend.calls('POST', '/sos'), hasLength(1));
    expect(find.text('Đã gửi. Nhân viên đang được báo.'), findsOneWidget);
    expect(backend.calls('POST', '/sos/7/place'), isEmpty);
    expect(find.text('Về màn Hôm nay'), findsNothing);
    expect(find.text('Đóng'), findsOneWidget);
    await backHome(tester);
    await tester.pumpAndSettle();
  });

  testWidgets('BR_47_openingHome_savesFacilityAndRepresentativeNumbers_forOfflineUse', (tester) async {
    backend.on('GET', '/sos/contacts', 200, {
      'facilityPhone': '02838000007',
      'emergencyNumber': '115',
      'familyName': 'Lê Văn Cường',
      'familyPhone': '0911000101',
    });
    await pumpButton(tester);
    await tester.pump(const Duration(milliseconds: 300));

    expect(await store.read(sosFacilityPhoneKey), '02838000007');
    expect(await store.read(sosFamilyPhoneKey), '0911000101');
    expect(await store.read(sosFamilyNameKey), 'Lê Văn Cường');
  });

  testWidgets('BR_47_contactsUnavailable_keepsOldSavedNumbers', (tester) async {
    await store.write(sosFamilyPhoneKey, '0900000000');
    backend.on('GET', '/sos/contacts', 500, {'errorCode': 'X'});
    await pumpButton(tester);
    await tester.pump(const Duration(milliseconds: 300));

    expect(await store.read(sosFamilyPhoneKey), '0900000000');
  });

  testWidgets('BR_47_offlineFirstPress_showsSavedFamilyNumber', (tester) async {
    await store.write(sosFacilityPhoneKey, '02838000009');
    await store.write(sosFamilyPhoneKey, '0911000101');
    await store.write(sosFamilyNameKey, 'Lê Văn Cường');
    backend.down = true;
    await pumpButton(tester);
    await press(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Máy chưa kết nối mạng.'), findsOneWidget);
    expect(find.text('Gọi người nhà: Lê Văn Cường'), findsOneWidget);
    expect(find.text('Gọi viện: 02838000009'), findsOneWidget);
  });

  testWidgets('BR_47_sentOver3MinutesNoOneReceived_showsCallFacilityButton', (tester) async {
    final old = DateTime.now().subtract(const Duration(minutes: 10)).toUtc().toIso8601String();
    backend
      ..on('POST', '/sos', 201, {...status('SENT'), 'sentAt': old})
      ..on('GET', '/sos/current', 200, {...status('SENT'), 'sentAt': old});
    await pumpButton(tester);
    await press(tester);
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Chưa có ai tới?'), findsOneWidget);
    expect(find.text('Gọi viện: 02838000001'), findsOneWidget);
  });

  testWidgets('BR_47_sentJustNow_noCallFacilityButton', (tester) async {
    final recent = DateTime.now().toUtc().toIso8601String();
    backend
      ..on('POST', '/sos', 201, {...status('SENT'), 'sentAt': recent})
      ..on('GET', '/sos/current', 200, {...status('SENT'), 'sentAt': recent});
    await pumpButton(tester);
    await press(tester);
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Chưa có ai tới?'), findsNothing);
  });

  testWidgets('BR_47_sentOver3Minutes_butReceived_noCallFacilityButton', (tester) async {
    final old = DateTime.now().subtract(const Duration(minutes: 10)).toUtc().toIso8601String();
    backend
      ..on('POST', '/sos', 201, {...status('RECEIVED', receiver: 'Lý Thị Mai'), 'sentAt': old})
      ..on('GET', '/sos/current', 200, {...status('RECEIVED', receiver: 'Lý Thị Mai'), 'sentAt': old});
    await pumpButton(tester);
    await press(tester);
    await tester.pump(const Duration(milliseconds: 100));

    expect(find.text('Lý Thị Mai đang đến.'), findsOneWidget);
    expect(find.text('Chưa có ai tới?'), findsNothing);
  });

  testWidgets('K9_offlineShowsSavedNumberAnd115_noQueue', (tester) async {
    await store.write(sosFacilityPhoneKey, '02838000009');
    backend.down = true;
    await pumpButton(tester);
    await press(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Chưa gửi được.'), findsOneWidget);
    expect(find.text('Máy chưa kết nối mạng.'), findsOneWidget);
    expect(find.text('Gọi viện: 02838000009'), findsOneWidget);
    expect(find.text('Gọi cấp cứu 115'), findsOneWidget);

    backend.down = false;
    await tester.pump(const Duration(seconds: 10));
    expect(backend.calls('POST', '/sos').length, 1);
  });

  testWidgets('FR_085_refusedShowsReasonAndContacts', (tester) async {
    backend.on('POST', '/sos', 409, {
      'errorCode': 'NOT_AT_FACILITY',
      'detail': 'Đang tạm vắng',
      'contacts': {'facilityPhone': '02838000002', 'emergencyNumber': '115'},
    });
    await pumpButton(tester);
    await press(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Đang ghi là tạm vắng hoặc ở bệnh viện.'), findsOneWidget);
    expect(find.text('Gọi viện: 02838000002'), findsOneWidget);
    expect(await store.read(sosFacilityPhoneKey), '02838000002');
  });

  testWidgets('BR_47_notAtFacility_familyCallFirst_facilityCallSecondary_positionSentWithPress', (tester) async {
    location.granted = true;
    backend.on('POST', '/sos', 409, {
      'errorCode': 'NOT_AT_FACILITY',
      'detail': 'Đang tạm vắng',
      'contacts': {
        'facilityPhone': '02838000002',
        'emergencyNumber': '115',
        'familyName': 'Nguyễn Thị Lan',
        'familyPhone': '0901234567',
      },
    });
    await pumpButton(tester);
    await press(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    // Vị trí gửi cùng lệnh bấm để người nhà xem
    expect(jsonDecode(backend.calls('POST', '/sos').single.body), {
      'latitude': 10.78,
      'longitude': 106.7,
      'accuracyMeters': 12,
      'measuredAt': '2026-11-06T02:00:00.000Z',
    });
    // Nút gọi người nhà to nhất, nằm trên cùng; gọi viện chỉ là nút phụ ở dưới 115
    expect(find.text('Gọi người nhà: Nguyễn Thị Lan'), findsOneWidget);
    expect(find.byType(OutlinedButton), findsWidgets);
    final family = tester.getTopLeft(find.text('Gọi người nhà: Nguyễn Thị Lan')).dy;
    expect(family, lessThan(tester.getTopLeft(find.text('Gọi cấp cứu 115')).dy));
    expect(
      tester.getTopLeft(find.text('Gọi cấp cứu 115')).dy,
      lessThan(tester.getTopLeft(find.text('Gọi viện: 02838000002')).dy),
    );
    expect(await store.read(sosFamilyPhoneKey), '0901234567');
    expect(await store.read(sosFamilyNameKey), 'Nguyễn Thị Lan');
  });

  testWidgets('BR_47_noLocationPermission_pressStillSent_withoutPosition', (tester) async {
    await pumpButton(tester);
    await press(tester);
    await tester.pump(const Duration(seconds: 5));

    expect(backend.calls('POST', '/sos'), hasLength(1));
    expect(jsonDecode(backend.calls('POST', '/sos').single.body), isEmpty);
  });

  testWidgets('FR_085_unboundDeviceDoesNotCall', (tester) async {
    await pumpButton(tester, deviceToken: null);
    await press(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));

    expect(find.text('Máy này chưa được gắn với tài khoản.'), findsOneWidget);
    expect(backend.calls('POST', '/sos'), isEmpty);
  });

  testWidgets('K10_sendsLocationWhileRequested', (tester) async {
    location.granted = true;
    backend
      ..on('POST', '/sos', 201, status('SENT', sendLocation: true))
      ..on('GET', '/sos/current', 200, status('SENT', sendLocation: true))
      ..on('POST', '/sos/7/location', 204);
    await pumpButton(tester);
    await press(tester);
    await tester.pump(const Duration(seconds: 5));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
    expect(backend.calls('POST', '/sos/7/location'), hasLength(1));
    expect(jsonDecode(backend.calls('POST', '/sos/7/location').single.body), {
      'latitude': 10.78,
      'longitude': 106.7,
      'accuracyMeters': 12,
      'measuredAt': '2026-11-06T02:00:00.000Z',
    });

    await tester.pump(const Duration(seconds: 10));
    await tester.pump();
    expect(backend.calls('POST', '/sos/7/location'), hasLength(2));

    backend.on('POST', '/sos/7/location', 409, {'errorCode': 'STOP_SENDING_LOCATION'});
    await tester.pump(const Duration(seconds: 10));
    await tester.pump();
    final sent = backend.calls('POST', '/sos/7/location').length;
    await tester.pump(const Duration(seconds: 20));
    await tester.pump();
    expect(backend.calls('POST', '/sos/7/location').length, sent);
    await backHome(tester);
    await tester.pumpAndSettle();
  });

  testWidgets('K11_permissionDeniedStillSends_notAskedAgain', (tester) async {
    backend
      ..on('POST', '/sos', 201, status('SENT', sendLocation: true))
      ..on('GET', '/sos/current', 200, status('SENT', sendLocation: true));
    await pumpButton(tester);
    for (var i = 0; i < 2; i++) {
      await press(tester);
      await tester.pump(const Duration(seconds: 5));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      expect(find.text('Đã gửi. Nhân viên đang được báo.'), findsOneWidget);
      await backHome(tester);
      await tester.pumpAndSettle();
    }
    expect(backend.calls('POST', '/sos'), hasLength(2));
    expect(backend.calls('POST', '/sos/7/location'), isEmpty);
    expect(location.asks, 1);
  });

  testWidgets('FR_085_firstUseIntroOnce', (tester) async {
    await tester.pumpWidget(
      MaterialApp(
        theme: AppTheme.resident(Brightness.light),
        home: SosIntroGate(store: store, child: const Text('Hôm nay')),
      ),
    );
    await tester.pumpAndSettle();
    expect(
      find.text('Nút Gọi người giúp báo nhân viên đang trực. Nút không thay chuông gọi ở đầu giường.'),
      findsOneWidget,
    );
    await tester.tap(find.text('Đã hiểu'));
    await tester.pumpAndSettle();
    expect(find.text('Hôm nay'), findsOneWidget);
    expect(await store.read(sosIntroSeenKey), isNotNull);
  });
}
