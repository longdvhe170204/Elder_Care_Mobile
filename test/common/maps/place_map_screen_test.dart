import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:latlong2/latlong.dart';
import 'package:mobile/common/maps/place_map_screen.dart';
import 'package:mobile/family/notifications/sos_outside_screen.dart';
import 'package:mobile/resident/sos/sos_button.dart' show SosLocationSource, SosPosition;

import '../../support/fake_backend.dart';

// Bản đồ trong app cho vị trí GPS của cụ: nhân viên xem cảnh báo SOS, người liên hệ chính xem thông báo SOS ngoài viện.
// Chỉ vẽ đường và thời gian ước tính; Google Maps chỉ là nút phụ.

class _Me implements SosLocationSource {
  _Me({this.granted = true, this.position});

  final bool granted;
  final SosPosition? position;

  @override
  Future<bool> requestPermission() async => granted;

  @override
  Future<SosPosition?> current() async => position;
}

class _Routes implements RouteService {
  _Routes(this.result);

  final MapRoute? result;
  LatLng? from;
  LatLng? to;

  @override
  Future<MapRoute?> route(LatLng from, LatLng to) async {
    this.from = from;
    this.to = to;
    return result;
  }
}

SosPosition _at(double lat, double lng) =>
    SosPosition(latitude: lat, longitude: lng, accuracyMeters: 8, measuredAt: DateTime.utc(2026, 11, 30, 3));

Future<void> _pump(WidgetTester tester, Widget screen) async {
  tester.view.physicalSize = const Size(420, 900);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  await tester.pumpWidget(MaterialApp(home: screen));
  await tester.pump(const Duration(milliseconds: 300));
}

void main() {
  testWidgets('BR_47_map_showsMarkerAndCaption_routeButtonDrawsDistanceAndTime', (tester) async {
    final routes = _Routes(
      MapRoute(points: const [LatLng(10.77, 106.69), LatLng(10.78, 106.70)], meters: 12300, seconds: 1500),
    );
    await _pump(
      tester,
      PlaceMapScreen(
        latitude: 10.78,
        longitude: 106.7,
        accuracyMeters: 12,
        caption: 'Đo lúc 10:00, sai số 12 m',
        myLocation: _Me(position: _at(10.77, 106.69)),
        routes: routes,
        openExternal: (_, _) async => true,
      ),
    );

    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.text('Đo lúc 10:00, sai số 12 m'), findsOneWidget);
    expect(find.text('Chỉ đường từ chỗ tôi'), findsOneWidget);
    expect(find.text('Mở Google Maps'), findsOneWidget);

    await tester.tap(find.text('Chỉ đường từ chỗ tôi'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(routes.from, const LatLng(10.77, 106.69));
    expect(routes.to, const LatLng(10.78, 106.7));
    expect(find.text('Cách bạn 12,3 km, đi ô tô khoảng 25 phút'), findsOneWidget);
    expect(find.byType(PolylineLayer), findsOneWidget);
  });

  testWidgets('BR_47_map_noLocationPermission_explainsAndKeepsGoogleMaps', (tester) async {
    final routes = _Routes(null);
    await _pump(
      tester,
      PlaceMapScreen(
        latitude: 10.78,
        longitude: 106.7,
        myLocation: _Me(granted: false),
        routes: routes,
        openExternal: (_, _) async => true,
      ),
    );

    await tester.tap(find.text('Chỉ đường từ chỗ tôi'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('Chưa bật vị trí trên máy này'), findsOneWidget);
    expect(routes.from, isNull, reason: 'không có quyền thì không tìm đường');
    expect(find.text('Mở Google Maps'), findsOneWidget);
  });

  testWidgets('BR_47_map_routeNotFound_saysSo', (tester) async {
    await _pump(
      tester,
      PlaceMapScreen(
        latitude: 10.78,
        longitude: 106.7,
        myLocation: _Me(position: _at(10.77, 106.69)),
        routes: _Routes(null),
        openExternal: (_, _) async => true,
      ),
    );

    await tester.tap(find.text('Chỉ đường từ chỗ tôi'));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.textContaining('Không tìm được đường đi'), findsOneWidget);
  });

  testWidgets('BR_47_map_googleMapsButton_opensExternalWithTarget', (tester) async {
    double? lat;
    double? lng;
    await _pump(
      tester,
      PlaceMapScreen(
        latitude: 10.78,
        longitude: 106.7,
        myLocation: _Me(),
        routes: _Routes(null),
        openExternal: (a, b) async {
          lat = a;
          lng = b;
          return true;
        },
      ),
    );

    await tester.tap(find.text('Mở Google Maps'));
    await tester.pump();

    expect([lat, lng], [10.78, 106.7]);
  });

  testWidgets('BR_47_familySosOutside_withLocation_showsMapOnOpen', (tester) async {
    final backend = FakeBackend()
      ..on('GET', '/family-portal/sos-outside/5', 200, {
        'id': 5,
        'residentId': 9001,
        'residentStatus': 'TEMPORARILY_ABSENT',
        'latitude': 10.78,
        'longitude': 106.7,
        'accuracyMeters': 12,
        'measuredAt': '2026-11-30T03:00:00Z',
        'pressedAt': '2026-11-30T03:00:05Z',
      });
    await _pump(tester, SosOutsideScreen(api: backend.client(), pressId: 5, routes: _Routes(null)));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(FlutterMap), findsOneWidget);
    expect(find.textContaining('Bấm SOS lúc 30/11/2026 10:00'), findsOneWidget);
    expect(find.textContaining('đang không ở viện'), findsOneWidget);
  });

  testWidgets('BR_47_familySosOutside_withoutLocation_saysSoAndNoMap', (tester) async {
    final backend = FakeBackend()
      ..on('GET', '/family-portal/sos-outside/6', 200, {
        'id': 6,
        'residentId': 9001,
        'residentStatus': 'HOSPITALIZED',
        'latitude': null,
        'longitude': null,
        'accuracyMeters': null,
        'measuredAt': null,
        'pressedAt': '2026-11-30T03:00:05Z',
      });
    await _pump(tester, SosOutsideScreen(api: backend.client(), pressId: 6));
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.byType(FlutterMap), findsNothing);
    expect(find.textContaining('chưa gửi được vị trí'), findsOneWidget);
    expect(find.textContaining('đang ở bệnh viện'), findsOneWidget);
  });
}
