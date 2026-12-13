import 'dart:io';

import 'package:firebase_core/firebase_core.dart';

/// Alamat Cloudflare Worker Couzee (dering FCM + kredensial TURN).
/// Diisi saat build: --dart-define=COUZEE_WORKER_URL=https://...
/// Bukan rahasia; Worker memeriksa token Firebase setiap permintaan.
const String workerUrl = String.fromEnvironment('COUZEE_WORKER_URL');

/// Server STUN publik gratis, dipakai jika Worker belum diisi.
const List<Map<String, Object>> fallbackIceServers = [
  {
    'urls': ['stun:stun.l.google.com:19302', 'stun:stun1.l.google.com:19302'],
  },
];

/// Pengaturan kualitas video. Keduanya di Wi-Fi, jadi bitrate boleh tinggi;
/// WebRTC tetap menurunkannya sendiri jika jaringan sedang lambat.
class Quality {
  // Layar game: gerakan halus lebih penting daripada ketajaman.
  static const screenWidth = 1280;
  static const screenHeight = 720;
  static const screenFps = 30;
  static const screenMaxBitrate = 2500 * 1000;
  static const screenMinBitrate = 300 * 1000;

  // Video wajah, seperti panggilan video biasa.
  static const faceWidth = 640;
  static const faceHeight = 480;
  static const faceFps = 24;
  static const faceMaxBitrate = 700 * 1000;

  // Saat ada yang berbagi game, wajah hanya tampil kecil: dikirim lebih
  // ringan supaya tenaga dan jaringan dipakai untuk layar game.
  static const faceWhileSharingScale = 2.0;
  static const faceWhileSharingFps = 15;
  static const faceWhileSharingBitrate = 250 * 1000;
}

/// Detik sebelum tombol dan tab wajah hilang sendiri.
const int autoHideSeconds = 5;

/// Pengaturan Firebase, diisi saat build lewat --dart-define dari GitHub
/// Secrets (lihat PANDUAN.md). Tidak ada file konfigurasi di repositori.
FirebaseOptions firebaseOptions() {
  const apiKey = String.fromEnvironment('COUZEE_FB_API_KEY');
  const projectId = String.fromEnvironment('COUZEE_FB_PROJECT_ID');
  const senderId = String.fromEnvironment('COUZEE_FB_SENDER_ID');
  const androidAppId = String.fromEnvironment('COUZEE_FB_ANDROID_APP_ID');
  const iosAppId = String.fromEnvironment('COUZEE_FB_IOS_APP_ID');
  return FirebaseOptions(
    apiKey: apiKey,
    appId: Platform.isIOS ? iosAppId : androidAppId,
    messagingSenderId: senderId,
    projectId: projectId,
    iosBundleId: Platform.isIOS ? 'id.couzee.couzee' : null,
  );
}
