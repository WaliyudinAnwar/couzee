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

/// Pengaturan kualitas untuk tablet RAM 4 GB (lihat dokumen rencana).
class Quality {
  static const screenWidth = 960;
  static const screenHeight = 540;
  static const screenFps = 15;
  static const faceWidth = 320;
  static const faceHeight = 240;
  static const faceFps = 15;
  static const screenMaxBitrate = 900 * 1000;
  static const faceMaxBitrate = 150 * 1000;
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
