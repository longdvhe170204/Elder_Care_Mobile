import 'dart:async';
import 'dart:math';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:lucide_icons_flutter/lucide_icons.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../common/api/api_client.dart';
import '../../common/auth/secure_store.dart';
import '../../common/auth/session_controller.dart';
import '../../common/theme/app_theme.dart';

// Nút "Gọi người giúp" của người cao tuổi (012 T071, T074; FR-085, Q-372 → Q-374; 007 FR-047d, FR-047f, FR-047h,
// FR-047j; DESIGN.md 15.6). Lệnh /sos thuộc 007, dùng token thiết bị (002 research A-15), không cần phiên. Không xếp hàng
// gửi sau: không gửi được thì hiện số của viện đã lưu và 115.

/// Số liên hệ của viện nhận được gần nhất (FR-085: hiện khi mất kết nối, bị từ chối).
const sosFacilityPhoneKey = 'sos.facilityPhone';

/// Họ tên và số điện thoại của người liên hệ chính, lưu để gọi được cả khi mất mạng (cụ ở nhà hoặc bệnh viện).
const sosFamilyPhoneKey = 'sos.familyPhone';
const sosFamilyNameKey = 'sos.familyName';

/// Đã xem màn giới thiệu "nút không thay chuông gọi" (FR-085).
const sosIntroSeenKey = 'sos.introSeen';

/// Vị trí GPS gửi cho lần bấm (007 `LocationReport`).
class SosPosition {
  const SosPosition({
    required this.latitude,
    required this.longitude,
    required this.accuracyMeters,
    required this.measuredAt,
  });

  final double latitude;
  final double longitude;
  final double accuracyMeters;
  final DateTime measuredAt;

  Map<String, dynamic> toJson() => {
    'latitude': latitude,
    'longitude': longitude,
    'accuracyMeters': accuracyMeters,
    'measuredAt': measuredAt.toUtc().toIso8601String(),
  };
}

/// Nguồn vị trí; chỉ xin quyền khi đang dùng ứng dụng, không theo dõi nền (007 FR-047h, Q-373).
abstract class SosLocationSource {
  Future<bool> requestPermission();

  Future<SosPosition?> current();
}

class GeolocatorLocationSource implements SosLocationSource {
  const GeolocatorLocationSource();

  @override
  Future<bool> requestPermission() async {
    if (!await Geolocator.isLocationServiceEnabled()) return false;
    var permission = await Geolocator.checkPermission();
    if (permission == LocationPermission.denied) permission = await Geolocator.requestPermission();
    return permission == LocationPermission.whileInUse || permission == LocationPermission.always;
  }

  @override
  Future<SosPosition?> current() async {
    Position p;
    try {
      p = await Geolocator.getCurrentPosition(
        locationSettings: const LocationSettings(timeLimit: Duration(seconds: 3)),
      );
    } on Exception {
      // Chưa bắt được GPS kịp: dùng vị trí cuối máy biết (ghi rõ thời điểm đo), không có thì thôi
      final last = await Geolocator.getLastKnownPosition();
      if (last == null) return null;
      p = last;
    }
    return SosPosition(
      latitude: p.latitude,
      longitude: p.longitude,
      accuracyMeters: p.accuracy,
      measuredAt: p.timestamp,
    );
  }
}

/// Quyền vị trí trong phiên chạy của ứng dụng: từ chối thì không hỏi lại (research F-18).
bool? _locationGranted;

@visibleForTesting
void resetSosLocationAsked() => _locationGranted = null;

String _uuid() {
  final r = Random.secure();
  final b = List<int>.generate(16, (_) => r.nextInt(256));
  b[6] = (b[6] & 0x0f) | 0x40;
  b[8] = (b[8] & 0x3f) | 0x80;
  final h = b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
  return '${h.substring(0, 8)}-${h.substring(8, 12)}-${h.substring(12, 16)}-${h.substring(16, 20)}-${h.substring(20)}';
}

Future<void> _call(String number) => launchUrl(Uri(scheme: 'tel', path: number));

/// Nút nhỏ ở góc trên bên phải màn đầu, xa chỗ ngón cái hay chạm (tránh bấm nhầm). Chạm mở màn SOS đỏ; chưa gửi gì cho đến
/// khi chạm nút to trên màn đó.
class SosButton extends StatefulWidget {
  const SosButton({super.key, required this.api, required this.store, this.location});

  final ApiClient api;
  final SecureStore store;
  final SosLocationSource? location;

  @override
  State<SosButton> createState() => _SosButtonState();
}

class _SosButtonState extends State<SosButton> {
  ApiClient get api => widget.api;
  SecureStore get store => widget.store;
  SosLocationSource? get location => widget.location;

  @override
  void initState() {
    super.initState();
    unawaited(_saveContacts());
  }

  /// Lưu sẵn số để gọi (viện, người đại diện) lúc còn mạng, để lần bị chặn đầu tiên mà mất mạng vẫn có số. Lỗi thì bỏ
  /// qua: số cũ trong máy vẫn dùng được.
  Future<void> _saveContacts() async {
    try {
      final token = await store.read(SessionController.deviceTokenKey);
      if (token == null) return;
      final body = await api.requestJson('GET', '/sos/contacts', headers: {'X-Device-Token': token});
      if (body is! Map<String, dynamic>) return;
      final facility = body['facilityPhone'] as String?;
      if (facility != null && facility.isNotEmpty) await store.write(sosFacilityPhoneKey, facility);
      final familyPhone = body['familyPhone'] as String?;
      if (familyPhone != null && familyPhone.isNotEmpty) {
        await store.write(sosFamilyPhoneKey, familyPhone);
        await store.write(sosFamilyNameKey, body['familyName'] as String? ?? '');
      }
    } on Exception {
      // Mất mạng hoặc lỗi: giữ số đã lưu
    }
  }

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return Semantics(
      button: true,
      label: 'Gọi người giúp. Chạm để mở màn gọi, chưa gửi ngay.',
      excludeSemantics: true,
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 56, minWidth: 56),
        child: FilledButton.icon(
          style: FilledButton.styleFrom(
            backgroundColor: colors.error,
            foregroundColor: colors.onError,
            padding: const EdgeInsets.symmetric(horizontal: 16),
            minimumSize: const Size(56, 56),
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(AppRadius.md)),
          ),
          onPressed: () => Navigator.of(context).push<void>(
            MaterialPageRoute(
              builder: (_) =>
                  _SosScreen(api: api, store: store, location: location ?? const GeolocatorLocationSource()),
            ),
          ),
          icon: const Icon(LucideIcons.siren),
          label: const Text('SOS'),
        ),
      ),
    );
  }
}

/// Màn SOS toàn đỏ: một nút trắng rất to, chạm là gửi ngay; "Bấm nhầm" ở dưới, nhỏ hơn nhiều (Q-372).
class _SosScreen extends StatefulWidget {
  const _SosScreen({required this.api, required this.store, required this.location});

  final ApiClient api;
  final SecureStore store;
  final SosLocationSource location;

  @override
  State<_SosScreen> createState() => _SosScreenState();
}

class _SosScreenState extends State<_SosScreen> {
  bool _sending = false;

  @override
  void initState() {
    super.initState();
    // Xin quyền vị trí ngay khi mở màn, trước khi cụ chạm nút to: lúc đang gấp không ai kịp bấm "Cho phép"
    unawaited(_askLocationEarly());
  }

  Future<void> _askLocationEarly() async {
    try {
      _locationGranted ??= await widget.location.requestPermission();
    } on Exception {
      _locationGranted = false;
    }
  }

  /// Vị trí lúc bấm, chờ tối đa 3 giây; không có quyền hoặc không bắt được thì gửi SOS không kèm vị trí.
  Future<Map<String, dynamic>> _positionBody() async {
    if (_locationGranted != true) return const {};
    try {
      final position = await widget.location.current().timeout(const Duration(seconds: 3));
      return position?.toJson() ?? const {};
    } on Exception {
      return const {};
    }
  }

  Future<void> _send() async {
    if (_sending) return;
    unawaited(HapticFeedback.heavyImpact());
    setState(() => _sending = true);
    final saved = await widget.store.read(sosFacilityPhoneKey);
    final savedFamily = _Family(
      name: await widget.store.read(sosFamilyNameKey),
      phone: await widget.store.read(sosFamilyPhoneKey),
    );
    final token = await widget.store.read(SessionController.deviceTokenKey);
    if (!mounted) return;
    if (token == null) {
      _fail('Máy này chưa được gắn với tài khoản.', saved, savedFamily);
      return;
    }
    try {
      final body = await widget.api.post(
        '/sos',
        await _positionBody(),
        headers: {'X-Device-Token': token, 'Idempotency-Key': _uuid()},
      );
      if (!mounted || body == null) return;
      final phone = (body['contacts'] as Map<String, dynamic>?)?['facilityPhone'] as String?;
      if (phone != null) await widget.store.write(sosFacilityPhoneKey, phone);
      if (!mounted) return;
      await Navigator.of(context).pushReplacement(
        MaterialPageRoute<void>(
          builder: (_) => _StatusScreen(api: widget.api, token: token, location: widget.location, first: body),
        ),
      );
    } on ApiUnreachable {
      _fail('Máy chưa kết nối mạng.', saved, savedFamily);
    } on ApiProblem catch (e) {
      final contacts = e.properties['contacts'] as Map<String, dynamic>?;
      final phone = contacts?['facilityPhone'] as String?;
      if (phone != null) await widget.store.write(sosFacilityPhoneKey, phone);
      final family = _Family(name: contacts?['familyName'] as String?, phone: contacts?['familyPhone'] as String?);
      if (family.has) {
        await widget.store.write(sosFamilyPhoneKey, family.phone!);
        await widget.store.write(sosFamilyNameKey, family.name ?? '');
      }
      // Cụ không ở viện: nhân viên không tới được nên gọi người nhà trước; lỗi khác giữ thứ tự cũ (gọi viện trước)
      _fail(
        _reason(e),
        phone ?? saved,
        family.has ? family : savedFamily,
        familyFirst: e.errorCode == 'NOT_AT_FACILITY' && family.has,
      );
    }
  }

  static String _reason(ApiProblem e) => switch (e.errorCode) {
    'NOT_AT_FACILITY' => 'Đang ghi là tạm vắng hoặc ở bệnh viện.',
    'NOT_PRESENT' => 'Đang ghi là chưa có mặt ở viện.',
    'INVALID_DEVICE' => 'Máy này chưa được gắn với tài khoản.',
    _ => 'Viện chưa nhận được.',
  };

  void _fail(String reason, String? phone, _Family family, {bool familyFirst = false}) {
    if (!mounted) return;
    Navigator.of(context).pushReplacement(
      MaterialPageRoute<void>(
        builder: (_) => _FailedScreen(reason: reason, facilityPhone: phone, family: family, familyFirst: familyFirst),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    const red = Color(0xFFC62828);
    // Chữ phóng to quá thì nút tròn bị ép nhỏ; giới hạn 1,3 lần để nút luôn to và chạm được (chữ đã lớn sẵn)
    final media = MediaQuery.of(context);
    return MediaQuery(
      data: media.copyWith(textScaler: media.textScaler.clamp(maxScaleFactor: 1.3)),
      child: Scaffold(
        backgroundColor: red,
        body: SafeArea(
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Semantics(
                  header: true,
                  liveRegion: true,
                  child: Text(
                    _sending ? 'Đang gửi…' : 'Chạm nút trắng để gọi nhân viên',
                    style: text.headlineMedium?.copyWith(color: Colors.white, fontWeight: FontWeight.w700),
                    textAlign: TextAlign.center,
                  ),
                ),
                const SizedBox(height: 16),
                Expanded(
                  child: Semantics(
                    button: true,
                    label: 'Gọi người giúp. Chạm để gửi ngay.',
                    excludeSemantics: true,
                    child: Material(
                      color: Colors.white,
                      shape: const CircleBorder(),
                      child: InkWell(
                        customBorder: const CircleBorder(),
                        onTap: _sending ? null : _send,
                        child: Center(
                          child: FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Padding(
                              padding: const EdgeInsets.all(24),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  const Icon(LucideIcons.siren, size: 96, color: red),
                                  const SizedBox(height: 12),
                                  Text(
                                    'GỌI NGƯỜI GIÚP',
                                    style: text.displaySmall?.copyWith(color: red, fontWeight: FontWeight.w800),
                                    textAlign: TextAlign.center,
                                  ),
                                ],
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                const SizedBox(height: 16),
                OutlinedButton(
                  style: OutlinedButton.styleFrom(
                    foregroundColor: Colors.white,
                    side: const BorderSide(color: Colors.white, width: 2),
                    minimumSize: const Size.fromHeight(56),
                  ),
                  onPressed: _sending ? null : () => Navigator.of(context).pop(),
                  child: const Text('Bấm nhầm, quay lại'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// Một phòng của tầng (từ `GET /sos/floors`).
class _SosRoom {
  const _SosRoom(this.id, this.name);

  final int id;
  final String name;
}

/// Một tầng kèm phòng; [label] là "Tầng 2 · Nhà B".
class _SosFloor {
  const _SosFloor(this.id, this.label, this.rooms);

  final int id;
  final String label;
  final List<_SosRoom> rooms;
}

/// Tầng và phòng để cụ chọn, kèm tầng và phòng của giường cụ (đưa lên đầu danh sách).
class _SosSpots {
  const _SosSpots(this.ownFloorId, this.ownRoomId, this.floors);

  final int? ownFloorId;
  final int? ownRoomId;
  final List<_SosFloor> floors;

  static _SosSpots? parse(Object? body) {
    if (body is! Map<String, dynamic>) return null;
    final floors = <_SosFloor>[
      for (final f in (body['floors'] as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>())
        _SosFloor(f['id'] as int, f['buildingName'] == null ? '${f['name']}' : '${f['name']} · ${f['buildingName']}', [
          for (final r in (f['rooms'] as List<dynamic>? ?? const []).whereType<Map<String, dynamic>>())
            _SosRoom(r['id'] as int, r['name'] as String),
        ]),
    ];
    final own = body['ownFloorId'] as int?;
    // Tầng của cụ lên đầu
    floors.sort((a, b) => (a.id == own ? 0 : 1).compareTo(b.id == own ? 0 : 1));
    return _SosSpots(own, body['ownRoomId'] as int?, floors);
  }
}

/// Khu chung của tầng, ngoài các phòng (biểu tượng kèm chữ, WCAG 1.4.1).
const _areas = [
  ('RESTROOM', 'Nhà vệ sinh', LucideIcons.toilet),
  ('CORRIDOR', 'Hành lang', LucideIcons.doorOpen),
  ('COMMON_ROOM', 'Phòng sinh hoạt chung', LucideIcons.sofa),
  ('YARD', 'Ngoài sân', LucideIcons.trees),
];

// Mỗi nơi có biểu tượng Lucide (bộ chung của dự án) kèm chữ; biểu tượng không đứng một mình (WCAG 1.4.1).
const _places = [
  ('ROOM', 'Phòng tôi', LucideIcons.bed),
  ('RESTROOM', 'Nhà vệ sinh', LucideIcons.toilet),
  ('CORRIDOR', 'Hành lang', LucideIcons.doorOpen),
  ('COMMON_ROOM', 'Phòng sinh hoạt chung', LucideIcons.sofa),
  ('YARD', 'Ngoài sân', LucideIcons.trees),
  ('OTHER', 'Chỗ khác', LucideIcons.mapPin),
];

/// Sau khi gửi: tự cập nhật mỗi 5 giây; nơi đang ở chọn một lần; gửi vị trí khi backend yêu cầu. Không có nút hủy.
class _StatusScreen extends StatefulWidget {
  const _StatusScreen({required this.api, required this.token, required this.location, required this.first});

  final ApiClient api;
  final String token;
  final SosLocationSource location;
  final Map<String, dynamic> first;

  @override
  State<_StatusScreen> createState() => _StatusScreenState();
}

class _StatusScreenState extends State<_StatusScreen> {
  late Map<String, dynamic> _status = widget.first;
  late final int _pressId = widget.first['pressId'] as int;
  Timer? _poll;
  Timer? _locationTimer;
  String? _chosenPlace;
  _SosSpots? _spots;
  bool _spotsFailed = false;
  _SosFloor? _pickedFloor;
  bool _otherFloor = false;
  // Nút "Bấm nhầm? Hủy" chỉ hiện vài giây đầu sau khi gửi (máy chủ cho dư 30 giây); đã có người nhận thì máy chủ từ chối
  late final DateTime _cancelUntil = DateTime.now().add(const Duration(seconds: 5));
  Timer? _cancelTimer;
  bool _cancelled = false;
  String? _cancelProblem;
  String? _savedPlace;
  bool _placeLocked = false;
  bool _stopLocation = false;
  bool _locationStarted = false;

  Map<String, String> get _headers => {'X-Device-Token': widget.token};

  @override
  void initState() {
    super.initState();
    _poll = Timer.periodic(const Duration(seconds: 5), (_) => _refresh());
    _cancelTimer = Timer(const Duration(seconds: 5), () => mounted ? setState(() {}) : null);
    _startLocation();
    unawaited(_loadSpots());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _cancelTimer?.cancel();
    _locationTimer?.cancel();
    super.dispose();
  }

  Future<void> _refresh() async {
    try {
      final body = await widget.api.requestJson('GET', '/sos/current', headers: _headers);
      if (!mounted || body is! Map<String, dynamic>) return;
      setState(() => _status = body);
      if (body['sendLocation'] != true) {
        _locationTimer?.cancel();
        _locationStarted = false;
      } else {
        // Backend bật gửi vị trí sau lần đầu: bắt đầu gửi
        unawaited(_startLocation());
      }
    } on Exception {
      // Mất kết nối giữa chừng: giữ trạng thái cuối, lần sau hỏi lại
    }
  }

  Future<void> _startLocation() async {
    if (_status['sendLocation'] != true || _locationStarted || _stopLocation) return;
    _locationStarted = true;
    _locationGranted ??= await widget.location.requestPermission();
    if (_locationGranted != true || !mounted) return;
    await _sendLocation();
    final seconds = _status['locationIntervalSeconds'] as int? ?? 30;
    if (!_stopLocation && mounted) {
      _locationTimer = Timer.periodic(Duration(seconds: seconds), (_) => _sendLocation());
    }
  }

  Future<void> _sendLocation() async {
    if (_stopLocation) return;
    try {
      final position = await widget.location.current();
      if (position == null) return;
      await widget.api.requestJson('POST', '/sos/$_pressId/location', body: position.toJson(), headers: _headers);
    } on ApiProblem {
      // 409 STOP_SENDING_LOCATION hoặc cảnh báo đã đóng: dừng gửi
      _stopLocation = true;
      _locationTimer?.cancel();
    } on Exception {
      // Mất kết nối: lần sau gửi lại
    }
  }

  /// Tải tầng và phòng để cụ chọn bằng nút lớn. Không tải được thì dùng màn sáu nơi chung, không chặn cụ.
  Future<void> _loadSpots() async {
    try {
      final spots = _SosSpots.parse(await widget.api.requestJson('GET', '/sos/floors', headers: _headers));
      if (!mounted) return;
      setState(() {
        _spots = spots;
        _spotsFailed = spots == null || spots.floors.isEmpty;
      });
    } on Exception {
      if (!mounted) return;
      setState(() => _spotsFailed = true);
    }
  }

  /// Gửi nơi, tầng và phòng cụ chọn. Cụ chọn nhầm thì bấm "Chọn lại nơi" và gửi lại; backend cho đổi đến khi có người tới.
  Future<void> _submitPlace(String code, String label, {_SosFloor? floor, int? roomId}) async {
    final text = floor == null ? label : (label.isEmpty ? floor.label : '$label, ${floor.label}');
    setState(() {
      _chosenPlace = text;
      _pickedFloor = null;
      _otherFloor = false;
    });
    try {
      await widget.api.requestJson(
        'POST',
        '/sos/$_pressId/place',
        body: {'place': code, if (floor != null) 'floorId': floor.id, 'roomId': ?roomId},
        headers: _headers,
      );
      _savedPlace = text;
    } on ApiProblem catch (e) {
      // 409: nhân viên đã tới hoặc cảnh báo đã kết thúc, không đổi nơi được nữa; giữ nơi đã ghi trước đó
      if (e.status == 409 && mounted) {
        setState(() {
          _placeLocked = true;
          _chosenPlace = _savedPlace;
        });
      }
    } on Exception {
      // Không bắt buộc (007 FR-047f): không gửi được thì thôi
    }
  }

  bool get _canCancel => !_cancelled && _status['status'] == 'SENT' && DateTime.now().isBefore(_cancelUntil);

  /// Cụ bấm nhầm: hủy ngay. Đã có nhân viên tiếp nhận hoặc quá thời gian thì máy chủ từ chối (409).
  Future<void> _cancel() async {
    try {
      await widget.api.requestJson('POST', '/sos/$_pressId/cancel', headers: _headers);
      _poll?.cancel();
      _locationTimer?.cancel();
      _stopLocation = true;
      if (mounted) setState(() => _cancelled = true);
    } on ApiProblem {
      if (mounted) setState(() => _cancelProblem = 'Đã có nhân viên nhận, không hủy được nữa.');
    } on Exception {
      if (mounted) setState(() => _cancelProblem = 'Chưa hủy được, máy chưa kết nối mạng.');
    }
  }

  void _chooseAgain() => setState(() {
    _chosenPlace = null;
    _pickedFloor = null;
    _otherFloor = false;
  });

  /// Tầng giường của cụ (khi biết); chọn nơi mặc định nằm ở tầng này.
  _SosFloor? get _ownFloor {
    final spots = _spots;
    if (spots == null) return null;
    return spots.floors.where((f) => f.id == spots.ownFloorId).firstOrNull;
  }

  /// Chạm một trong sáu ô: nơi ở tầng giường của cụ. "Ở phòng" gửi kèm phòng của cụ khi biết.
  Future<void> _submitOwnFloor((String, String, IconData) place) {
    final floor = _ownFloor;
    if (floor == null) return _submitPlace(place.$1, place.$2);
    final spots = _spots!;
    final room = place.$1 == 'ROOM' ? floor.rooms.where((r) => r.id == spots.ownRoomId).firstOrNull : null;
    return _submitPlace(place.$1, room?.name ?? place.$2, floor: floor, roomId: room?.id);
  }

  // Ô và nút của màn chọn nơi: đích chạm cao tối thiểu 72–88 (WCAG 2.5.8 chỉ đòi 24), chữ tự xuống dòng khi phóng 200%
  // (1.4.4), biểu tượng luôn kèm chữ (1.4.1), nơi của cụ nổi bật bằng nền đặc và chữ "của bạn" chứ không chỉ bằng màu.

  /// Ô lớn trong lưới: biểu tượng trên, chữ dưới.
  Widget _tile(String label, VoidCallback onTap, {IconData? icon}) => OutlinedButton(
    style: OutlinedButton.styleFrom(
      minimumSize: const Size(56, 88),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
    ),
    onPressed: onTap,
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        if (icon != null) ...[Icon(icon, size: 28), const SizedBox(height: 6)],
        Text(label, textAlign: TextAlign.center),
      ],
    ),
  );

  /// Nút rộng hết hàng, nền đặc: dùng cho nơi của chính cụ (tầng, phòng).
  Widget _ownButton(String label, VoidCallback onTap, IconData icon) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: FilledButton.icon(
      style: FilledButton.styleFrom(minimumSize: const Size.fromHeight(80)),
      onPressed: onTap,
      icon: Icon(icon),
      label: Text(label, textAlign: TextAlign.center),
    ),
  );

  /// Lưới hai cột; các ô cùng hàng cao bằng nhau.
  List<Widget> _grid(List<Widget> tiles) => [
    for (var i = 0; i < tiles.length; i += 2) ...[
      IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(child: tiles[i]),
            const SizedBox(width: 12),
            Expanded(child: i + 1 < tiles.length ? tiles[i + 1] : const SizedBox.shrink()),
          ],
        ),
      ),
      const SizedBox(height: 12),
    ],
  ];

  Widget _heading(String text, TextTheme theme) => Semantics(
    header: true,
    child: Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(text, style: theme.titleLarge),
    ),
  );

  Widget _label(String text, TextTheme theme, ColorScheme colors) => Padding(
    padding: const EdgeInsets.only(top: 4, bottom: 12),
    child: Text(text, style: theme.titleMedium?.copyWith(color: colors.onSurfaceVariant)),
  );

  /// Chỉ khi cụ bấm "Tôi ở tầng khác" (hoặc không biết tầng giường): chọn tầng rồi chọn chỗ ở tầng đó.
  List<Widget> _floorStep(TextTheme text, ColorScheme colors) {
    final spots = _spots!;
    final own = spots.floors.where((f) => f.id == spots.ownFloorId).firstOrNull;
    final others = spots.floors.where((f) => f != own).toList();
    return [
      if (_otherFloor)
        Align(
          alignment: Alignment.centerLeft,
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size(56, 56)),
            onPressed: () => setState(() => _otherFloor = false),
            icon: const Icon(LucideIcons.arrowLeft),
            label: const Text('Quay lại'),
          ),
        ),
      if (_otherFloor) const SizedBox(height: 16),
      _heading('Bạn đang ở tầng nào?', text),
      if (own != null)
        _ownButton('${own.label} (tầng của bạn)', () => setState(() => _pickedFloor = own), LucideIcons.house),
      if (others.isNotEmpty) ...[
        if (own != null) _label('Tầng khác', text, colors),
        ..._grid([
          for (final f in others) _tile(f.label, () => setState(() => _pickedFloor = f), icon: LucideIcons.building2),
        ]),
      ],
    ];
  }

  /// Bước 2: chọn chỗ ở tầng đó. "Chọn lại tầng" luôn ở đầu màn (lối thoát không phải cuộn); phòng của cụ rộng hết hàng;
  /// phòng khác và khu chung thành lưới; "Không rõ" ở cuối.
  List<Widget> _spotStep(TextTheme text, ColorScheme colors) {
    final spots = _spots!;
    final floor = _pickedFloor!;
    final ownRoom = floor.id == spots.ownFloorId ? floor.rooms.where((r) => r.id == spots.ownRoomId).firstOrNull : null;
    final rooms = floor.rooms.where((r) => r != ownRoom).toList();
    return [
      Align(
        alignment: Alignment.centerLeft,
        child: OutlinedButton.icon(
          style: OutlinedButton.styleFrom(minimumSize: const Size(56, 56)),
          onPressed: () => setState(() => _pickedFloor = null),
          icon: const Icon(LucideIcons.arrowLeft),
          label: const Text('Chọn lại tầng'),
        ),
      ),
      const SizedBox(height: 16),
      _heading('Ở chỗ nào, ${floor.label}?', text),
      if (ownRoom != null)
        _ownButton(
          '${ownRoom.name} (phòng của bạn)',
          () => _submitPlace('ROOM', ownRoom.name, floor: floor, roomId: ownRoom.id),
          LucideIcons.bed,
        ),
      if (rooms.isNotEmpty) ...[
        _label('Phòng', text, colors),
        ..._grid([
          for (final r in rooms)
            _tile(
              r.name,
              () => _submitPlace('ROOM', r.name, floor: floor, roomId: r.id),
              icon: LucideIcons.doorClosed,
            ),
        ]),
      ],
      _label('Khu chung', text, colors),
      ..._grid([for (final a in _areas) _tile(a.$2, () => _submitPlace(a.$1, a.$2, floor: floor), icon: a.$3)]),
      TextButton(
        style: TextButton.styleFrom(minimumSize: const Size.fromHeight(56)),
        onPressed: () => _submitPlace('OTHER', '', floor: floor),
        child: const Text('Không rõ'),
      ),
    ];
  }

  /// Nơi đã ghi: thẻ xác nhận, rồi "Chọn lại nơi" (nếu còn đổi được) trên "Về màn Hôm nay".
  List<Widget> _doneStep(TextTheme text, ColorScheme colors) {
    final arrived = _status['status'] == 'ARRIVED';
    return [
      Semantics(
        liveRegion: true,
        child: DecoratedBox(
          decoration: BoxDecoration(color: colors.primaryContainer, borderRadius: BorderRadius.circular(AppRadius.md)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                Icon(LucideIcons.mapPin, color: colors.onPrimaryContainer),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    'Đã ghi: $_chosenPlace',
                    style: text.titleLarge?.copyWith(color: colors.onPrimaryContainer),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
      const SizedBox(height: 16),
      if (_placeLocked || arrived)
        Padding(
          padding: const EdgeInsets.only(bottom: 16),
          child: Text('Nhân viên đã tới nên không đổi nơi được nữa.', style: text.bodyLarge),
        )
      else
        Padding(
          padding: const EdgeInsets.only(bottom: 12),
          child: OutlinedButton.icon(
            style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(56)),
            onPressed: _chooseAgain,
            icon: const Icon(LucideIcons.refreshCw),
            label: const Text('Chọn lại nơi'),
          ),
        ),
    ];
  }

  String get _message {
    final name = _status['receiverName'] as String?;
    return switch (_status['status']) {
      'RECEIVED' => '${name ?? 'Nhân viên'} đang đến.',
      'ARRIVED' => '${name ?? 'Nhân viên'} đã tới.',
      _ => 'Đã gửi. Nhân viên đang được báo.',
    };
  }

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    if (_cancelled) {
      return Scaffold(
        body: SafeArea(
          child: ListView(
            padding: const EdgeInsets.all(16),
            children: [
              const SizedBox(height: 32),
              Semantics(
                liveRegion: true,
                child: Column(
                  children: [
                    Icon(LucideIcons.circleCheck, size: 48, color: colors.primary),
                    const SizedBox(height: 12),
                    Text(
                      'Đã hủy. Nhân viên biết là không cần tới.',
                      style: text.headlineMedium,
                      textAlign: TextAlign.center,
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 24),
              FilledButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Đóng')),
            ],
          ),
        ),
      );
    }
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const SizedBox(height: 32),
            Semantics(
              liveRegion: true,
              child: Column(
                children: [
                  Icon(LucideIcons.circleCheck, size: 48, color: Theme.of(context).colorScheme.primary),
                  const SizedBox(height: 12),
                  Text(_message, style: text.headlineMedium, textAlign: TextAlign.center),
                ],
              ),
            ),
            const SizedBox(height: 24),
            if (_canCancel)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: OutlinedButton.icon(
                  style: OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(64)),
                  onPressed: _cancel,
                  icon: const Icon(LucideIcons.undo2),
                  label: const Text('Hủy, tôi bấm nhầm'),
                ),
              ),
            if (_cancelProblem != null)
              Padding(
                padding: const EdgeInsets.only(bottom: 16),
                child: Text(_cancelProblem!, style: text.bodyLarge, textAlign: TextAlign.center),
              ),
            if (_waitedLong && _facilityPhone != null) ...[
              Text('Chưa có ai tới?', style: text.titleMedium, textAlign: TextAlign.center),
              const SizedBox(height: 8),
              OutlinedButton(onPressed: () => _call(_facilityPhone!), child: Text('Gọi viện: $_facilityPhone')),
              const SizedBox(height: 24),
            ],
            if (_chosenPlace != null)
              ..._doneStep(text, colors)
            else if (!_spotsFailed && _spots == null) ...[
              _heading('Bạn đang ở đâu?', text),
              const Center(child: CircularProgressIndicator()),
              const SizedBox(height: 24),
            ] else if (!_spotsFailed && _pickedFloor != null) ...[
              ..._spotStep(text, colors),
              const SizedBox(height: 12),
            ] else if (!_spotsFailed && (_otherFloor || _ownFloor == null)) ...[
              ..._floorStep(text, colors),
              const SizedBox(height: 12),
            ] else ...[
              // Mặc định một câu hỏi, sáu ô lớn, tầng tự lấy theo tầng giường: cụ chạm đúng một ô (hoặc bỏ qua)
              _heading('Bạn đang ở đâu?', text),
              ..._grid([for (final p in _places) _tile(p.$2, () => _submitOwnFloor(p), icon: p.$3)]),
              if (!_spotsFailed && _ownFloor != null && _spots!.floors.length > 1)
                TextButton(
                  style: TextButton.styleFrom(minimumSize: const Size.fromHeight(56)),
                  onPressed: () => setState(() => _otherFloor = true),
                  child: const Text('Tôi ở tầng khác'),
                ),
              const SizedBox(height: 12),
            ],
            TextButton(
              style: TextButton.styleFrom(minimumSize: const Size.fromHeight(56)),
              onPressed: () => Navigator.of(context).pop(),
              child: const Text('Đóng'),
            ),
          ],
        ),
      ),
    );
  }

  /// Đã gửi hơn 3 phút mà chưa có ai nhận: hiện thêm nút gọi viện để cụ yên tâm (hệ thống vẫn tự báo lại và leo thang).
  bool get _waitedLong {
    if (_status['status'] != 'SENT') return false;
    final sentAt = DateTime.tryParse('${_status['sentAt']}');
    return sentAt != null && DateTime.now().difference(sentAt) >= const Duration(minutes: 3);
  }

  String? get _facilityPhone => (_status['contacts'] as Map<String, dynamic>?)?['facilityPhone'] as String?;
}

/// Không gửi được: lý do bằng câu thường, gọi viện và 115 (FR-085, DESIGN.md 15.6).
/// Người liên hệ chính của cụ (họ tên có thể trống).
class _Family {
  const _Family({this.name, this.phone});

  final String? name;
  final String? phone;

  bool get has => phone != null && phone!.isNotEmpty;

  String get label => name == null || name!.isEmpty ? 'Gọi người nhà' : 'Gọi người nhà: $name';
}

class _FailedScreen extends StatelessWidget {
  const _FailedScreen({
    required this.reason,
    required this.facilityPhone,
    this.family = const _Family(),
    this.familyFirst = false,
  });

  final String reason;
  final String? facilityPhone;
  final _Family family;

  /// Cụ ở nhà hoặc bệnh viện: nút gọi người nhà to nhất, gọi viện chỉ là nút phụ.
  final bool familyFirst;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    final colors = Theme.of(context).colorScheme;
    return Scaffold(
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            const SizedBox(height: 32),
            Semantics(
              liveRegion: true,
              child: Text('Chưa gửi được.', style: text.headlineMedium?.copyWith(color: colors.error)),
            ),
            const SizedBox(height: 8),
            Text(reason, style: text.bodyLarge),
            const SizedBox(height: 24),
            if (familyFirst && family.has) ...[
              SizedBox(
                height: 72,
                child: FilledButton(onPressed: () => _call(family.phone!), child: Text(family.label)),
              ),
              const SizedBox(height: 12),
              FilledButton(onPressed: () => _call('115'), child: const Text('Gọi cấp cứu 115')),
              const SizedBox(height: 12),
              if (facilityPhone != null) ...[
                OutlinedButton(onPressed: () => _call(facilityPhone!), child: Text('Gọi viện: $facilityPhone')),
                const SizedBox(height: 12),
              ],
            ] else ...[
              if (facilityPhone != null) ...[
                FilledButton(onPressed: () => _call(facilityPhone!), child: Text('Gọi viện: $facilityPhone')),
                const SizedBox(height: 12),
              ],
              FilledButton(onPressed: () => _call('115'), child: const Text('Gọi cấp cứu 115')),
              const SizedBox(height: 12),
              if (family.has) ...[
                OutlinedButton(onPressed: () => _call(family.phone!), child: Text(family.label)),
                const SizedBox(height: 12),
              ],
            ],
            OutlinedButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Về màn Hôm nay')),
          ],
        ),
      ),
    );
  }
}

/// Lần dùng đầu: giới thiệu nút không thay chuông gọi (FR-085); xem một lần.
class SosIntroGate extends StatefulWidget {
  const SosIntroGate({super.key, required this.store, required this.child});

  final SecureStore store;
  final Widget child;

  @override
  State<SosIntroGate> createState() => _SosIntroGateState();
}

class _SosIntroGateState extends State<SosIntroGate> {
  bool? _seen;

  @override
  void initState() {
    super.initState();
    widget.store.read(sosIntroSeenKey).then((v) {
      if (mounted) setState(() => _seen = v != null);
    });
  }

  @override
  Widget build(BuildContext context) {
    if (_seen != false) return widget.child;
    final text = Theme.of(context).textTheme;
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Spacer(),
              Text(
                'Nút Gọi người giúp báo nhân viên đang trực. Nút không thay chuông gọi ở đầu giường.',
                style: text.headlineSmall,
              ),
              const Spacer(),
              FilledButton(
                onPressed: () async {
                  await widget.store.write(sosIntroSeenKey, DateTime.now().toUtc().toIso8601String());
                  if (mounted) setState(() => _seen = true);
                },
                child: const Text('Đã hiểu'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
