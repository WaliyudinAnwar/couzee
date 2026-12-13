import 'dart:io';
import 'dart:typed_data';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import '../config.dart';
import 'package:flutter_local_notifications/flutter_local_notifications.dart';

/// Dering di tablet Android saat Couzee tertutup. Worker mengirim pesan data
/// FCM prioritas tinggi; pesan ini memunculkan notifikasi layar penuh seperti
/// panggilan telepon. Membukanya membuka Couzee di layar "menelepon".
class Ring {
  static final _plugin = FlutterLocalNotificationsPlugin();
  // Saluran baru (v2) karena suara saluran lama tidak bisa diubah setelah dibuat.
  static const _channel = AndroidNotificationChannel(
    'couzee_ring_v2',
    'Panggilan masuk',
    description: 'Dering saat sepupu menelepon',
    importance: Importance.max,
    playSound: true,
    sound: RawResourceAndroidNotificationSound('couzee_dering'),
    audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
  );

  /// FLAG_INSISTENT: suara dering diulang terus sampai dijawab atau ditutup.
  static final _insistent = Int32List.fromList(<int>[4]);

  static Future<void> init() async {
    if (!Platform.isAndroid) return;
    await _setUp();
    FirebaseMessaging.onBackgroundMessage(_onBackground);
  }

  static Future<void> _setUp() async {
    await _plugin.initialize(
      settings: const InitializationSettings(
        android: AndroidInitializationSettings('@mipmap/ic_launcher'),
      ),
    );
    final android = _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await android?.deleteNotificationChannel(channelId: 'couzee_ring');
    await android?.createNotificationChannel(_channel);
  }

  static Future<void> show(String caller) => _plugin.show(
    id: 1,
    title: '$caller menelepon!',
    body: 'Sentuh untuk menjawab',
    notificationDetails: NotificationDetails(
      android: AndroidNotificationDetails(
        _channel.id,
        _channel.name,
        channelDescription: _channel.description,
        importance: Importance.max,
        priority: Priority.max,
        category: AndroidNotificationCategory.call,
        fullScreenIntent: true,
        timeoutAfter: 30000,
        playSound: true,
        sound: const RawResourceAndroidNotificationSound('couzee_dering'),
        additionalFlags: _insistent,
        audioAttributesUsage: AudioAttributesUsage.notificationRingtone,
      ),
    ),
  );

  static Future<void> cancel() => _plugin.cancel(id: 1);
}

@pragma('vm:entry-point')
Future<void> _onBackground(RemoteMessage m) async {
  if (m.data['type'] != 'ring') return;
  await Firebase.initializeApp(options: firebaseOptions());
  await Ring._setUp();
  await Ring.show(m.data['from'] ?? 'Sepupu');
}
