import 'dart:math';

import 'package:flutter/foundation.dart';

import '../api/api_client.dart';
import 'biometric_auth.dart';
import 'secure_store.dart';

/// Loại tài khoản (api-002 `UserInfo.type`); cũng là cổng của phiên (`UserInfo.portal`, Q-462).
enum AccountType { staff, familyMember, resident }

AccountType? _accountType(Object? code) => switch (code) {
  'STAFF' => AccountType.staff,
  'FAMILY_MEMBER' => AccountType.familyMember,
  'RESIDENT' => AccountType.resident,
  _ => null,
};

/// Mã cổng gửi `PUT /me/portal` (api-002, Q-462).
String portalCode(AccountType portal) => portal == AccountType.familyMember ? 'FAMILY_MEMBER' : 'STAFF';

/// Người dùng đang đăng nhập (api-002 `UserInfo`).
class UserInfo {
  const UserInfo({
    required this.accountId,
    required this.type,
    this.fullName,
    this.phoneNumber,
    this.email,
    required this.mustChangePassword,
    this.sessionIdleTimeoutSeconds,
    this.roles = const {},
    this.portal,
    this.portals = const {},
  });

  factory UserInfo.fromJson(Map<String, dynamic> json) => UserInfo(
    accountId: (json['accountId'] as num).toInt(),
    type: _accountType(json['type']) ?? AccountType.resident,
    fullName: json['fullName'] as String?,
    phoneNumber: json['phoneNumber'] as String?,
    email: json['email'] as String?,
    mustChangePassword: json['mustChangePassword'] == true,
    sessionIdleTimeoutSeconds: (json['sessionIdleTimeoutSeconds'] as num?)?.toInt(),
    roles: {...?(json['roles'] as List?)?.whereType<String>()},
    portal: _accountType(json['portal']),
    portals: {...?(json['portals'] as List?)?.map(_accountType).whereType<AccountType>()},
  );

  final int accountId;
  final AccountType type;
  final String? fullName;
  final String? phoneNumber;
  final String? email;
  final bool mustChangePassword;

  /// Thời gian không thao tác của kênh phiên (CFG-M15-10); chỉ `GET /me` trả, `null` khi kênh không tự đăng xuất.
  final int? sessionIdleTimeoutSeconds;

  /// Mã actor của các vai trò (`AC-04`…; api-002 `UserInfo.roles`); app nhân viên chọn điều hướng theo đây (spec
  /// 2026-11-20 điều hướng theo vai trò).
  final Set<String> roles;

  /// Cổng của phiên (Q-462); `null` khi tài khoản có hai cổng mà chưa chọn. [type], [roles] theo cổng này.
  final AccountType? portal;

  /// Cổng tài khoản dùng được (Q-462).
  final Set<AccountType> portals;

  /// Tài khoản vừa là nhân viên vừa là người thân: chọn cổng sau đăng nhập, đổi được trong phiên (Q-462).
  bool get hasBothPortals => portals.contains(AccountType.staff) && portals.contains(AccountType.familyMember);

  /// Phải chọn cổng trước khi dùng (backend trả 409 `PORTAL_REQUIRED` cho lệnh khác).
  bool get needsPortal => hasBothPortals && portal == null;
}

enum SessionStatus {
  /// Đang đọc phiên đã lưu.
  starting,
  signedOut,

  /// Phải đổi mật khẩu trước khi dùng (002 FR-006).
  mustChangePassword,

  /// Vừa đăng nhập lần đầu trên máy: hỏi một lần có mở bằng sinh trắc học không (DESIGN.md 15.6).
  offerBiometric,

  /// Đã bật mở khóa sinh trắc học: chờ vân tay hoặc khuôn mặt (002 FR-074).
  locked,

  /// Tài khoản vừa là nhân viên vừa là người thân chọn "Nhân viên của viện" hay "Người thân" (Q-462): sau mỗi lần đăng
  /// nhập, và khi đổi cổng trong phiên.
  choosePortal,
  signedIn,
}

/// Phiên đăng nhập của app (002 T046, T047 phần chung; T097): token phiên và token thiết bị trong kho an toàn, mã
/// thiết bị UUID tạo một lần trên máy. Một máy một phiên (FR-014a): nhân viên đăng nhập trên máy dùng chung kết thúc
/// phiên của người trước ở backend. Phiên của người cao tuổi không hết theo thời gian (002 FR-010, FR-013a), nên app chỉ
/// quay về màn đăng nhập khi backend trả 401.
class SessionController extends ChangeNotifier {
  SessionController({required this.api, required this.store, required this.biometric});

  static const tokenKey = 'session.token';
  static const deviceTokenKey = 'session.deviceToken';
  static const deviceIdKey = 'device.id';
  static const userTypeKey = 'session.userType';
  static const accountIdKey = 'session.accountId';
  static const rolesKey = 'session.roles';

  /// Tên đăng nhập của nhân viên, người thân: màn đăng nhập lại khi hết phiên chỉ cho đúng tài khoản (002 T047c).
  static const usernameKey = 'session.username';
  static const biometricKey = 'resident.biometric';
  static const biometricOfferedKey = 'resident.biometricOffered';

  final ApiClient api;
  final SecureStore store;
  final BiometricAuth biometric;

  SessionStatus status = SessionStatus.starting;
  UserInfo? user;

  /// Máy đã gắn với tài khoản người cao tuổi (có token thiết bị); backend chỉ cho tài khoản đó đăng nhập (002 FR-014a).
  bool boundToResident = false;

  /// Câu báo cho màn đăng nhập, ví dụ sau khi đổi mật khẩu.
  String? notice;

  /// Tên đăng nhập của phiên nhân viên, người thân; `null` khi không biết.
  String? username;

  /// Mở app: lấy mã thiết bị, đọc phiên đã lưu và kiểm lại với backend.
  Future<void> start() async {
    api.deviceId = await _deviceId();
    boundToResident = await store.read(deviceTokenKey) != null;
    api.token = await store.read(tokenKey);
    username = await store.read(usernameKey);
    if (api.token == null) {
      return _set(SessionStatus.signedOut);
    }
    try {
      user = UserInfo.fromJson((await api.get('/me'))!);
      await _remember(user!);
    } on ApiProblem catch (p) {
      if (p.status == 401) {
        await _clear();
        return _set(SessionStatus.signedOut);
      }
      rethrow;
    } on ApiUnreachable {
      // Mất mạng lúc mở app: phiên vẫn còn, dùng loại tài khoản đã lưu (DESIGN.md 15.6: màn xem dùng dữ liệu gần nhất)
      final type = await store.read(userTypeKey);
      user = UserInfo(
        // Hàng đợi ngoại tuyến gắn bản ghi với tài khoản của phiên (002 FR-014a)
        accountId: int.tryParse(await store.read(accountIdKey) ?? '') ?? 0,
        type: AccountType.values.firstWhere((t) => t.name == type, orElse: () => AccountType.resident),
        mustChangePassword: false,
        roles: {...?(await store.read(rolesKey))?.split(',').where((r) => r.isNotEmpty)},
      );
    }
    if (user!.mustChangePassword) {
      return _set(SessionStatus.mustChangePassword);
    }
    if (user!.needsPortal) {
      return _set(SessionStatus.choosePortal);
    }
    _set(await store.read(biometricKey) == 'on' ? SessionStatus.locked : SessionStatus.signedIn);
  }

  /// Quét mã QR nhân viên đưa (002 FR-069): gắn máy này và nhận token thiết bị cho nút SOS.
  Future<void> qrLogin(String code) async {
    await _signedIn(await api.post('/auth/qr-login', {'code': code}));
  }

  /// Mật khẩu dự phòng (002 FR-069), kênh app người cao tuổi cũng gắn máy.
  Future<void> _residentPasswordLogin(String username, String password) async =>
      _signedIn(await _requestPasswordLogin(username, password, 'RESIDENT_APP'));

  Future<Map<String, dynamic>?> _requestPasswordLogin(String username, String password, String channel) =>
      api.post('/auth/login', {'username': username, 'password': password, 'channel': channel});

  /// Một biểu mẫu cho cả ba loại tài khoản, dùng kênh đăng nhập theo hợp đồng api-002.
  Future<void> appLogin(String username, String password) async {
    if (boundToResident) return _residentPasswordLogin(username, password);
    final Map<String, dynamic>? response;
    try {
      response = await _requestPasswordLogin(username, password, 'MOBILE_APP');
    } on ApiProblem catch (problem) {
      // LoginService trả lỗi này sau khi kiểm đúng mật khẩu và xác định tài khoản người cao tuổi.
      if (problem.status != 422 ||
          problem.errorCode != 'INVALID_VALUE' ||
          problem.detail != 'Người cao tuổi đăng nhập bằng mã QR') {
        rethrow;
      }
      return _residentPasswordLogin(username, password);
    }
    this.username = username;
    await store.write(usernameKey, username);
    await _signedIn(response);
  }

  /// Đăng nhập lại khi hết phiên (002 T047c; DESIGN.md 9.1): đúng tài khoản đang dùng và không phải đổi mật khẩu thì chỉ
  /// thay token, màn đang mở giữ nguyên phần đang nhập; khác thì vào như đăng nhập mới (`ElderCareApp` dựng lại theo tài
  /// khoản nên không lộ phần đang nhập của người trước).
  Future<void> resume(String username, String password) async {
    final response = await _requestPasswordLogin(username, password, 'MOBILE_APP');
    final next = UserInfo.fromJson(response!['user'] as Map<String, dynamic>);
    if (next.accountId != user?.accountId || next.mustChangePassword || response['mustChangePassword'] == true) {
      this.username = username;
      await store.write(usernameKey, username);
      return _signedIn(response);
    }
    api.token = response['token'] as String;
    await store.write(tokenKey, api.token!);
  }

  /// Đăng xuất (002 FR-013): báo backend kết thúc phiên nếu còn mạng, rồi về màn đăng nhập. [notice] là câu báo cho màn
  /// đăng nhập, ví dụ khi phiên bị kết thúc vì tài khoản không còn Hoạt động.
  Future<void> signOut({String? notice, bool callBackend = true}) async {
    if (callBackend) {
      try {
        await api.post('/auth/logout', const {});
      } on ApiProblem {
        // Phiên đã hết ở backend: vẫn đăng xuất trên máy
      } on ApiUnreachable {
        // Mất mạng: phiên ở backend kết thúc khi người khác đăng nhập trên máy này (FR-014a)
      }
    }
    await _clear();
    // Người cao tuổi tự đăng xuất thì backend gỡ thiết bị (FR-070, chủ dự án chốt 2026-11-29): máy quên token thiết bị
    // và cài đặt vân tay để về màn đăng nhập chung như máy chưa gắn
    if (boundToResident) {
      await store.delete(deviceTokenKey);
      await store.delete(biometricKey);
      await store.delete(biometricOfferedKey);
      boundToResident = false;
    }
    this.notice = notice;
    _set(SessionStatus.signedOut);
  }

  /// Đổi mật khẩu. Người cao tuổi đăng nhập lại (BR-M15-24); nhân viên, người thân giữ phiên.
  Future<void> changePassword(String currentPassword, String newPassword) async {
    await api.post('/auth/change-password', {'currentPassword': currentPassword, 'newPassword': newPassword});
    final current = user;
    if (current == null) return;
    if (current.type != AccountType.resident) {
      if (status == SessionStatus.signedIn) return;
      user = UserInfo(
        accountId: current.accountId,
        type: current.type,
        fullName: current.fullName,
        phoneNumber: current.phoneNumber,
        email: current.email,
        roles: current.roles,
        sessionIdleTimeoutSeconds: current.sessionIdleTimeoutSeconds,
        mustChangePassword: false,
        portal: current.portal,
        portals: current.portals,
      );
      return _set(user!.needsPortal ? SessionStatus.choosePortal : SessionStatus.signedIn);
    }
    await _clear();
    notice = 'Đã đổi mật khẩu. Quét mã mới hoặc dùng mật khẩu mới để vào.';
    _set(SessionStatus.signedOut);
  }

  /// Chọn cổng cho phiên (Q-462, `PUT /me/portal`): người dùng theo cổng mới (loại, vai trò); không cần đăng nhập lại.
  Future<void> choosePortal(AccountType portal) async {
    final body = await api.requestJson('PUT', '/me/portal', body: {'portal': portalCode(portal)});
    user = UserInfo.fromJson(body! as Map<String, dynamic>);
    await _remember(user!);
    _set(SessionStatus.signedIn);
  }

  /// Mở lại màn chọn cổng để đổi cổng trong phiên (Q-462); chỉ tài khoản có hai cổng.
  void switchPortal() {
    if (user?.hasBothPortals == true) _set(SessionStatus.choosePortal);
  }

  /// Ở màn chọn cổng mà đã có cổng thì quay lại cổng đang dùng.
  void keepPortal() {
    if (user?.portal != null) _set(SessionStatus.signedIn);
  }

  Future<void> answerBiometricOffer({required bool enable}) async {
    await store.write(biometricOfferedKey, 'yes');
    if (enable && await biometric.authenticate('Mở ứng dụng bằng vân tay hoặc khuôn mặt')) {
      await store.write(biometricKey, 'on');
    }
    _set(SessionStatus.signedIn);
  }

  Future<void> unlock() async {
    if (await biometric.authenticate('Mở ứng dụng')) {
      _set(SessionStatus.signedIn);
    }
  }

  Future<void> _signedIn(Map<String, dynamic>? response) async {
    final body = response!;
    api.token = body['token'] as String;
    await store.write(tokenKey, api.token!);
    final deviceToken = body['deviceToken'] as String?;
    if (deviceToken != null) {
      await store.write(deviceTokenKey, deviceToken);
      boundToResident = true;
    }
    user = UserInfo.fromJson(body['user'] as Map<String, dynamic>);
    await _remember(user!);
    if (user!.mustChangePassword || body['mustChangePassword'] == true) {
      return _set(SessionStatus.mustChangePassword);
    }
    if (user!.needsPortal) {
      return _set(SessionStatus.choosePortal);
    }
    // Mở bằng sinh trắc học chỉ cho người cao tuổi (002 FR-074); máy dùng chung của nhân viên không giữ khóa riêng
    if (user!.type != AccountType.resident) {
      return _set(SessionStatus.signedIn);
    }
    final offered = await store.read(biometricOfferedKey) == 'yes';
    _set(!offered && await biometric.isAvailable() ? SessionStatus.offerBiometric : SessionStatus.signedIn);
  }

  Future<void> _remember(UserInfo info) async {
    await store.write(userTypeKey, info.type.name);
    await store.write(accountIdKey, info.accountId.toString());
    await store.write(rolesKey, info.roles.join(','));
  }

  Future<String> _deviceId() async {
    final saved = await store.read(deviceIdKey);
    if (saved != null) return saved;
    final id = _uuidV4();
    await store.write(deviceIdKey, id);
    return id;
  }

  Future<void> _clear() async {
    api.token = null;
    user = null;
    username = null;
    await store.delete(tokenKey);
    await store.delete(usernameKey);
    await store.delete(rolesKey);
  }

  void _set(SessionStatus next) {
    status = next;
    notifyListeners();
  }

  static String _uuidV4() {
    final random = Random.secure();
    final bytes = List<int>.generate(16, (_) => random.nextInt(256));
    bytes[6] = (bytes[6] & 0x0f) | 0x40;
    bytes[8] = (bytes[8] & 0x3f) | 0x80;
    final hex = bytes.map((b) => b.toRadixString(16).padLeft(2, '0')).join();
    return '${hex.substring(0, 8)}-${hex.substring(8, 12)}-${hex.substring(12, 16)}-'
        '${hex.substring(16, 20)}-${hex.substring(20)}';
  }
}
