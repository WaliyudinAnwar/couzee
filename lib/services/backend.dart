import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import 'package:firebase_messaging/firebase_messaging.dart';

import '../config.dart';
import 'app_state.dart';

/// Semua yang lewat server gratis: Firestore (pasangan, profil, status siap,
/// sinyal panggilan) dan Cloudflare Worker (dering FCM, kredensial TURN).
class Backend {
  Backend(this.app);

  final AppState app;
  final _db = FirebaseFirestore.instance;

  String get uid => FirebaseAuth.instance.currentUser!.uid;
  Role get role => app.role!;
  DocumentReference<Map<String, dynamic>> get pairDoc =>
      _db.collection('pairs').doc(app.pairCode);
  DocumentReference<Map<String, dynamic>> get callDoc =>
      pairDoc.collection('calls').doc('current');

  /// Mengubah status panggilan [id], hanya jika dokumennya masih panggilan
  /// itu. Gagal (tidak diantrekan) saat jaringan mati, jadi perangkat yang
  /// baru tersambung lagi tidak menutup panggilan yang lebih baru.
  Future<void> setCallState(String id, String state) => _db.runTransaction((t) async {
    final snap = await t.get(callDoc);
    if (snap.data()?['id'] == id) t.update(callDoc, {'state': state});
  }, timeout: const Duration(seconds: 10));

  static Future<void> signIn() async {
    final auth = FirebaseAuth.instance;
    if (auth.currentUser == null) await auth.signInAnonymously();
  }

  /// Mengikat perangkat ini ke kode pasangan dengan perannya.
  /// Mengembalikan pesan kesalahan untuk orang tua, atau null jika berhasil.
  Future<String?> join() async {
    try {
      final snap = await pairDoc.get();
      final uids = Map<String, dynamic>.from(snap.data()?['uids'] ?? {});
      final current = uids[role.name];
      if (current == uid) return null;
      if (current != null) {
        return 'Peran ini sudah dipakai perangkat lain. Pakai kode pasangan baru.';
      }
      if (!snap.exists) {
        await pairDoc.set({'uids': {role.name: uid}});
      } else {
        await pairDoc.update({'uids.${role.name}': uid});
      }
      await publishProfile();
      return null;
    } on FirebaseException catch (e) {
      return 'Gagal terhubung (${e.code}).';
    }
  }

  Future<void> publishProfile() =>
      pairDoc.update({'profiles.${role.name}': app.me.toMap()});

  /// Status "siap main": dipakai tablet untuk tahu apakah iPhone sedang terbuka.
  Future<void> setOnline(bool online) => pairDoc.update({
    'presence.${role.name}': {'online': online, 'at': FieldValue.serverTimestamp()},
  });

  Stream<PairView> watchPair() => pairDoc.snapshots().map((s) {
    final d = s.data() ?? {};
    final other = otherRole(role);
    final presence = Map<String, dynamic>.from(d['presence'] ?? {});
    final p = Map<String, dynamic>.from(presence[other.name] ?? {});
    final at = (p['at'] as Timestamp?)?.toDate();
    final fresh = at != null && DateTime.now().difference(at) < const Duration(minutes: 3);
    return PairView(
      cousin: Profile.fromMap(
        Map<String, dynamic>.from(d['profiles']?[other.name] ?? {}),
        'Sepupu',
      ),
      // Data lama tanpa jenis perangkat: dulu kursi "anak" selalu iPhone.
      cousinIsIphone: (d['profiles']?[other.name]?['device'] as String?) == null
          ? other == Role.anak
          : d['profiles'][other.name]['device'] == 'ios',
      cousinOnline: p['online'] == true && fresh,
      paired: (d['uids'] as Map?)?.length == 2,
    );
  });

  /// Token FCM hanya dipakai di Android (iPhone tanpa akun berbayar tidak
  /// bisa menerima push dari server).
  Future<void> registerPushToken() async {
    if (!Platform.isAndroid) return;
    final messaging = FirebaseMessaging.instance;
    await messaging.requestPermission();
    messaging.onRegistered.listen(
      (t) => pairDoc.update({'tokens.${role.name}': t}),
    );
    await messaging.register();
  }

  /// Meminta Worker membunyikan perangkat sepupu lewat FCM.
  Future<void> ring() => _worker('/ring', {'pair': app.pairCode, 'to': otherRole(role).name});

  /// Kredensial TURN sementara dari Cloudflare, lewat Worker.
  Future<List<Map<String, dynamic>>> iceServers() async {
    try {
      final res = await _worker('/turn', {'pair': app.pairCode});
      final list = (res?['iceServers'] as List?)?.cast<Map<String, dynamic>>();
      if (list != null && list.isNotEmpty) return [...list, ...fallbackIceServers];
    } catch (_) {}
    return fallbackIceServers.map((e) => Map<String, dynamic>.from(e)).toList();
  }

  Future<Map<String, dynamic>?> _worker(String path, Map<String, Object?> body) async {
    if (workerUrl.isEmpty) return null;
    final token = await FirebaseAuth.instance.currentUser!.getIdToken();
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final req = await client.postUrl(Uri.parse('$workerUrl$path'));
      req.headers.set('authorization', 'Bearer $token');
      req.headers.contentType = ContentType.json;
      req.write(jsonEncode(body));
      final res = await req.close();
      final text = await res.transform(utf8.decoder).join();
      if (res.statusCode != 200) return null;
      return jsonDecode(text) as Map<String, dynamic>;
    } finally {
      client.close();
    }
  }
}

class PairView {
  const PairView({
    required this.cousin,
    required this.cousinOnline,
    required this.paired,
    required this.cousinIsIphone,
  });

  final Profile cousin;

  /// iPhone hanya bisa ditelepon saat Couzee-nya terbuka.
  final bool cousinIsIphone;
  final bool cousinOnline;
  final bool paired;
}
