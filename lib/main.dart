import 'package:flutter/foundation.dart' show kReleaseMode;
import 'package:flutter/material.dart';

import 'app.dart';
import 'common/api/api_client.dart';
import 'common/auth/biometric_auth.dart';
import 'common/auth/secure_store.dart';
import 'common/auth/session_controller.dart';
import 'common/notifications/push_coordinator.dart';
import 'common/notifications/push_messaging.dart';
import 'common/offline/offline_database.dart';
import 'common/offline/offline_queue.dart';

/// Máy chủ đã deploy (VPS). Có tên miền thì đổi thành `https://<tên miền>`.
const deployedServerUrl = 'http://160.187.229.110';

/// Địa chỉ backend. `--dart-define=API_BASE_URL=...` thắng nếu có; không có thì bản release (APK cài máy thật) gọi máy
/// chủ đã deploy, bản debug gọi máy tính chạy máy ảo Android.
const apiBaseUrl = String.fromEnvironment(
  'API_BASE_URL',
  defaultValue: kReleaseMode ? deployedServerUrl : 'http://10.0.2.2:8080',
);

/// App chung (000 T006): mở đăng nhập rồi chuyển theo loại tài khoản (`ElderCareApp`).
Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  final session = SessionController(
    api: ApiClient(baseUrl: apiBaseUrl),
    store: const DeviceSecureStore(),
    biometric: DeviceBiometricAuth(),
  );
  final queue = OfflineQueue(OfflineDatabase.onDevice(), session.api);
  final push = PushCoordinator(FirebasePushMessaging());
  runApp(ElderCareApp(session: session, queue: queue, push: push));
  await push.start(session);
  await session.start();
}
