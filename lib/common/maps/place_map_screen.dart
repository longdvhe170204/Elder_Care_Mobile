import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_map/flutter_map.dart';
import 'package:http/http.dart' as http;
import 'package:latlong2/latlong.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../resident/sos/sos_button.dart' show GeolocatorLocationSource, SosLocationSource;

// Bản đồ trong app cho vị trí GPS của cụ (nhân viên xem cảnh báo SOS, người nhà xem thông báo SOS ngoài viện). Nền bản
// đồ OpenStreetMap và đường đi từ máy chủ OSRM công cộng: miễn phí, không cần khóa. Chỉ vẽ đường và thời gian ước tính;
// ai cần dẫn đường từng bước thì mở Google Maps.

/// Một đường đi: các điểm, độ dài mét, thời gian giây.
class MapRoute {
  const MapRoute({required this.points, required this.meters, required this.seconds});

  final List<LatLng> points;
  final double meters;
  final double seconds;
}

/// Tìm đường giữa hai điểm; `null` khi không tìm được.
abstract class RouteService {
  Future<MapRoute?> route(LatLng from, LatLng to);
}

/// Đường đi bằng ô tô từ OSRM (máy chủ thử nghiệm công cộng; bản chạy thật nên dùng máy chủ riêng).
class OsrmRouteService implements RouteService {
  OsrmRouteService({http.Client? client, this.baseUrl = 'https://router.project-osrm.org'})
    : _client = client ?? http.Client();

  final http.Client _client;
  final String baseUrl;

  @override
  Future<MapRoute?> route(LatLng from, LatLng to) async {
    final uri = Uri.parse(
      '$baseUrl/route/v1/driving/${from.longitude},${from.latitude};${to.longitude},${to.latitude}'
      '?overview=full&geometries=geojson',
    );
    final response = await _client.get(uri).timeout(const Duration(seconds: 10));
    if (response.statusCode != 200) return null;
    final routes = (jsonDecode(response.body) as Map<String, dynamic>)['routes'] as List?;
    if (routes == null || routes.isEmpty) return null;
    final first = routes.first as Map<String, dynamic>;
    final coordinates = (first['geometry'] as Map<String, dynamic>)['coordinates'] as List;
    return MapRoute(
      points: [for (final c in coordinates) LatLng((c as List)[1] as double, c[0] as double)],
      meters: (first['distance'] as num).toDouble(),
      seconds: (first['duration'] as num).toDouble(),
    );
  }
}

Future<bool> _openGoogleMaps(double lat, double lng) => launchUrl(
  Uri.parse('https://www.google.com/maps/dir/?api=1&destination=$lat,$lng'),
  mode: LaunchMode.externalApplication,
);

String _distance(double meters) =>
    meters < 1000 ? '${meters.round()} m' : '${(meters / 1000).toStringAsFixed(1).replaceAll('.', ',')} km';

String _duration(double seconds) {
  final minutes = (seconds / 60).round();
  if (minutes < 1) return 'dưới 1 phút';
  if (minutes < 60) return '$minutes phút';
  return '${minutes ~/ 60} giờ ${minutes % 60} phút';
}

/// Bản đồ có điểm đánh dấu vị trí của cụ, vòng sai số, nút "Chỉ đường từ chỗ tôi" vẽ đường đi và nút mở Google Maps.
class PlaceMapScreen extends StatefulWidget {
  const PlaceMapScreen({
    super.key,
    required this.latitude,
    required this.longitude,
    this.title = 'Vị trí của cụ',
    this.caption,
    this.accuracyMeters,
    this.myLocation = const GeolocatorLocationSource(),
    this.routes,
    this.openExternal,
  });

  final double latitude;
  final double longitude;
  final String title;

  /// Dòng mô tả dưới bản đồ, như "Đo lúc 14:32, sai số 12 m".
  final String? caption;
  final double? accuracyMeters;
  final SosLocationSource myLocation;
  final RouteService? routes;
  final Future<bool> Function(double lat, double lng)? openExternal;

  @override
  State<PlaceMapScreen> createState() => _PlaceMapScreenState();
}

class _PlaceMapScreenState extends State<PlaceMapScreen> {
  final _map = MapController();
  late final RouteService _routes = widget.routes ?? OsrmRouteService();
  LatLng? _me;
  MapRoute? _route;
  String? _message;
  bool _busy = false;

  LatLng get _target => LatLng(widget.latitude, widget.longitude);

  Future<void> _showRoute() async {
    setState(() {
      _busy = true;
      _message = null;
    });
    try {
      final granted = await widget.myLocation.requestPermission();
      if (!granted) {
        _fail('Chưa bật vị trí trên máy này nên không vẽ được đường đi. Bạn vẫn mở được Google Maps.');
        return;
      }
      final position = await widget.myLocation.current();
      if (position == null) {
        _fail('Chưa lấy được vị trí của bạn. Thử lại ở nơi thoáng hơn.');
        return;
      }
      final me = LatLng(position.latitude, position.longitude);
      final route = await _routes.route(me, _target);
      if (!mounted) return;
      if (route == null) {
        setState(() {
          _me = me;
          _route = null;
          _message = 'Không tìm được đường đi. Bạn vẫn mở được Google Maps.';
          _busy = false;
        });
        return;
      }
      setState(() {
        _me = me;
        _route = route;
        _busy = false;
      });
      _map.fitCamera(
        CameraFit.coordinates(coordinates: [...route.points, me, _target], padding: const EdgeInsets.all(48)),
      );
    } on Exception {
      _fail('Chưa vẽ được đường đi (có thể mất mạng). Bạn vẫn mở được Google Maps.');
    }
  }

  void _fail(String message) {
    if (!mounted) return;
    setState(() {
      _message = message;
      _busy = false;
    });
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final scheme = Theme.of(context).colorScheme;
    final route = _route;
    return Scaffold(
      appBar: AppBar(title: Text(widget.title)),
      body: Column(
        children: [
          Expanded(
            child: Semantics(
              label: 'Bản đồ vị trí của cụ',
              child: FlutterMap(
                mapController: _map,
                options: MapOptions(initialCenter: _target, initialZoom: 16),
                children: [
                  TileLayer(
                    urlTemplate: 'https://tile.openstreetmap.org/{z}/{x}/{y}.png',
                    userAgentPackageName: 'vn.eldercare.mobile',
                  ),
                  if (widget.accuracyMeters != null && widget.accuracyMeters! > 0)
                    CircleLayer(
                      circles: [
                        CircleMarker(
                          point: _target,
                          radius: widget.accuracyMeters!,
                          useRadiusInMeter: true,
                          color: scheme.error.withValues(alpha: 0.15),
                          borderColor: scheme.error,
                          borderStrokeWidth: 1,
                        ),
                      ],
                    ),
                  if (route != null)
                    PolylineLayer(
                      polylines: [Polyline(points: route.points, strokeWidth: 5, color: scheme.primary)],
                    ),
                  MarkerLayer(
                    markers: [
                      Marker(
                        point: _target,
                        width: 48,
                        height: 48,
                        alignment: Alignment.topCenter,
                        child: Icon(LucideIcons.mapPin, color: scheme.error, size: 44),
                      ),
                      if (_me != null)
                        Marker(
                          point: _me!,
                          width: 22,
                          height: 22,
                          child: DecoratedBox(
                            decoration: BoxDecoration(
                              color: scheme.primary,
                              shape: BoxShape.circle,
                              border: Border.all(color: Colors.white, width: 3),
                            ),
                          ),
                        ),
                    ],
                  ),
                  const RichAttributionWidget(attributions: [TextSourceAttribution('© OpenStreetMap')]),
                ],
              ),
            ),
          ),
          SafeArea(
            top: false,
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                mainAxisSize: MainAxisSize.min,
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (widget.caption != null) Text(widget.caption!, style: text.bodyMedium),
                  if (route != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(
                        'Cách bạn ${_distance(route.meters)}, đi ô tô khoảng ${_duration(route.seconds)}',
                        style: text.titleMedium,
                      ),
                    ),
                  if (_message != null)
                    Padding(
                      padding: const EdgeInsets.only(top: 4),
                      child: Text(_message!, style: text.bodyMedium?.copyWith(color: scheme.error)),
                    ),
                  const SizedBox(height: 12),
                  FilledButton.icon(
                    onPressed: _busy ? null : _showRoute,
                    icon: _busy
                        ? const SizedBox(width: 18, height: 18, child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(LucideIcons.route),
                    label: const Text('Chỉ đường từ chỗ tôi'),
                  ),
                  const SizedBox(height: 8),
                  OutlinedButton.icon(
                    onPressed: () => (widget.openExternal ?? _openGoogleMaps)(widget.latitude, widget.longitude),
                    icon: const Icon(LucideIcons.externalLink),
                    label: const Text('Mở Google Maps'),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
