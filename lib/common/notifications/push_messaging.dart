import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Giữ kênh Khẩn cấp `urgent_alerts` của develop cùng các kênh `urgent`, `general` đang dùng.
const urgentChannelId = 'urgent_alerts';

/// Tin tới khi app chạy nền hoặc tắt: tin có phần `notification` hệ điều hành tự hiện trên kênh khẩn cấp, nên chỉ cần khởi
/// tạo Firebase để tiến trình nền chạy được.
@pragma('vm:entry-point')
Future<void> firebaseMessagingBackgroundHandler(RemoteMessage message) async {
  await Firebase.initializeApp();
}

/// Tạo kênh Android mức cao nhất, có âm thanh và rung, để thông báo khẩn cấp hiện đầu màn hình kể cả khi máy khóa.
Future<void> _createUrgentChannel() async {
  if (kIsWeb || defaultTargetPlatform != TargetPlatform.android) return;
  final android = FlutterLocalNotificationsPlugin()
      .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
  await android?.createNotificationChannel(
    const AndroidNotificationChannel(
      urgentChannelId,
      'Khẩn cấp',
      description: 'Gọi người giúp, sự cố cần xử lý ngay',
      importance: Importance.max,
      playSound: true,
      enableVibration: true,
    ),
  );
}

/// Nhận đẩy của thiết bị (009 FR-016, Q-305); test và máy chưa cấu hình Firebase dùng bản khác.
abstract class PushMessaging {
  /// Khởi tạo; `false` là máy này không nhận đẩy được.
  Future<bool> start();

  Future<void> requestPermission();

  Future<String?> token();

  Stream<String> get tokenRefresh;

  /// Có thông báo khi app đang mở, kèm mức (`data.level` của `InAppSender`).
  Stream<String?> get onMessage;

  /// Mã thông báo người dùng bấm khi app đang chạy nền.
  Stream<int> get onOpened;

  /// Mã thông báo đã mở app từ trạng thái tắt hẳn.
  Future<int?> initialOpened();
}

/// Không nhận đẩy: thiếu cấu hình Firebase, hoặc nền tảng không hỗ trợ.
class NoPushMessaging implements PushMessaging {
  const NoPushMessaging();

  @override
  Future<bool> start() async => false;

  @override
  Future<void> requestPermission() async {}

  @override
  Future<String?> token() async => null;

  @override
  Stream<String> get tokenRefresh => const Stream.empty();

  @override
  Stream<String?> get onMessage => const Stream.empty();

  @override
  Stream<int> get onOpened => const Stream.empty();

  @override
  Future<int?> initialOpened() async => null;
}

int? _notificationId(RemoteMessage message) => int.tryParse(message.data['notificationId'] as String? ?? '');

/// Kênh Android của thông báo (backend `FcmPushGateway` ghi cùng mã): Khẩn cấp hiện banner, có tiếng; còn lại mức thường.
const _urgentChannel = AndroidNotificationChannel(
  'urgent',
  'Khẩn cấp',
  description: 'Thông báo Khẩn cấp: hiện banner, có tiếng',
  importance: Importance.max,
);
const _generalChannel = AndroidNotificationChannel(
  'general',
  'Thông báo',
  description: 'Thông báo khác',
  importance: Importance.high,
);

/// Mã thông báo tóm tắt của nhóm, trùng `GroupedMessagingService`; số âm để không trùng mã thông báo.
const _urgentSummaryId = -1;
const _generalSummaryId = -2;

/// Firebase Cloud Messaging (research B-05). Cấu hình `google-services.json`, `GoogleService-Info.plist` không có trong kho
/// mã; thiếu thì [start] trả `false` và app chạy không có đẩy. Khi app đang mở, FCM không tự hiện thông báo: lớp này hiện
/// banner bằng thông báo cục bộ, bấm vào thì mở thông báo như bấm thông báo đẩy.
class FirebasePushMessaging implements PushMessaging {
  FirebaseMessaging get _messaging => FirebaseMessaging.instance;
  final _local = FlutterLocalNotificationsPlugin();
  final _opened = StreamController<int>.broadcast();
  int? _launchedFromBanner;

  @override
  Future<bool> start() async {
    try {
      await Firebase.initializeApp();
      FirebaseMessaging.onBackgroundMessage(firebaseMessagingBackgroundHandler);
    } on Object {
      return false;
    }
    await _local.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
        iOS: DarwinInitializationSettings(
          requestAlertPermission: false,
          requestBadgePermission: false,
          requestSoundPermission: false,
        ),
      ),
      onDidReceiveNotificationResponse: (response) {
        final id = int.tryParse(response.payload ?? '');
        if (id != null) _opened.add(id);
      },
    );
    final android = _local.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await android?.createNotificationChannel(_urgentChannel);
    await android?.createNotificationChannel(_generalChannel);
    await _createUrgentChannel();
    final launch = await _local.getNotificationAppLaunchDetails();
    if (launch?.didNotificationLaunchApp ?? false) {
      _launchedFromBanner = int.tryParse(launch!.notificationResponse?.payload ?? '');
    }
    FirebaseMessaging.onMessageOpenedApp.listen((message) {
      final id = _notificationId(message);
      if (id != null) _opened.add(id);
    });
    if (Platform.isIOS) {
      // iOS tự hiện banner khi app đang mở nếu bật tùy chọn này; không hiện thêm thông báo cục bộ để khỏi trùng
      await _messaging.setForegroundNotificationPresentationOptions(alert: true, badge: true, sound: true);
    } else {
      FirebaseMessaging.onMessage.listen(_showBanner);
    }
    return true;
  }

  /// Mỗi kênh một nhóm có thông báo tóm tắt, cùng nhóm và mã với `GroupedMessagingService` (Android): không có nhóm thì từ
  /// Android 16, khay còn thông báo cũ là hệ điều hành tự gom, không hiện banner của thông báo mới.
  Future<void> _showBanner(RemoteMessage message) async {
    final notification = message.notification;
    if (notification == null) return;
    final id = _notificationId(message);
    final channel = message.data['level'] == 'URGENT' ? _urgentChannel : _generalChannel;
    final group = 'eldercare.${channel.id}';
    await _local.show(
      id: channel == _urgentChannel ? _urgentSummaryId : _generalSummaryId,
      title: channel.name,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channel.id,
          channel.name,
          groupKey: group,
          setAsGroupSummary: true,
          groupAlertBehavior: GroupAlertBehavior.children,
        ),
      ),
    );
    await _local.show(
      id: id ?? message.hashCode,
      title: notification.title,
      body: notification.body,
      notificationDetails: NotificationDetails(
        android: AndroidNotificationDetails(
          channel.id,
          channel.name,
          channelDescription: channel.description,
          importance: channel.importance,
          priority: channel == _urgentChannel ? Priority.max : Priority.high,
          category: channel == _urgentChannel ? AndroidNotificationCategory.alarm : null,
          groupKey: group,
        ),
      ),
      payload: id?.toString(),
    );
  }

  @override
  Future<void> requestPermission() async {
    await _messaging.requestPermission();
  }

  // Backend gửi theo registration token (`FcmPushGateway`, `Message.setToken`); register(), onRegistered thay thế trả
  // Firebase Installation ID, đổi cần sửa cả backend.
  @override
  // ignore: deprecated_member_use
  Future<String?> token() => _messaging.getToken();

  @override
  // ignore: deprecated_member_use
  Stream<String> get tokenRefresh => _messaging.onTokenRefresh;

  @override
  Stream<String?> get onMessage => FirebaseMessaging.onMessage.map((message) => message.data['level'] as String?);

  /// Thông báo đẩy (app chạy nền) hoặc banner (app đang mở) được bấm.
  @override
  Stream<int> get onOpened => _opened.stream;

  @override
  Future<int?> initialOpened() async {
    final message = await _messaging.getInitialMessage();
    return message == null ? _launchedFromBanner : _notificationId(message);
  }
}
