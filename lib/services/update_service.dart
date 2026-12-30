import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

/// Nomor build aplikasi ini dan repo asalnya, diisi saat build oleh GitHub
/// Actions. Kosong (0) pada build lokal: pemeriksaan versi dilewati.
const int myBuild = int.fromEnvironment('COUZEE_BUILD');
const String _repo = String.fromEnvironment('COUZEE_REPO');

/// Build terbaru yang punya APK, dari daftar rilis GitHub. Dicari nomor
/// terbesar karena urutan daftar GitHub tidak selalu menurut nomor build.
int? latestApkBuild(Object? releases) {
  if (releases is! List) return null;
  int? best;
  for (final r in releases) {
    if (r is! Map || r['draft'] == true || r['prerelease'] == true) continue;
    final n = int.tryParse(RegExp(r'^build-(\d+)$').firstMatch('${r['tag_name']}')?.group(1) ?? '');
    final assets = r['assets'];
    final hasApk = assets is List && assets.any((a) => a is Map && a['name'] == 'Couzee.apk');
    if (n != null && hasApk && (best == null || n > best)) best = n;
  }
  return best;
}

/// Memeriksa apakah ada versi Couzee yang lebih baru (khusus Android).
/// Hanya memberi tahu: jika gagal atau tidak diperbarui, aplikasi tetap
/// berjalan seperti biasa.
class UpdateService extends ChangeNotifier {
  UpdateService({this.current = myBuild});

  static const _native = MethodChannel('couzee/native');
  static const _every = Duration(hours: 6);

  final int current;
  int? _latest;
  DateTime? _checkedAt;
  bool _busy = false;

  /// Nomor build terbaru, atau null jika belum diketahui.
  int? get latest => _latest;
  bool get available => current > 0 && (_latest ?? 0) > current;

  Future<void> check() async {
    if (!Platform.isAndroid || current == 0 || _repo.isEmpty || _busy) return;
    final at = _checkedAt;
    if (at != null && DateTime.now().difference(at) < _every) return;
    _busy = true;
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
    try {
      final found = await _fetch(client).timeout(const Duration(seconds: 15));
      if (found != null) {
        _checkedAt = DateTime.now();
        _latest = found;
        notifyListeners();
      }
    } catch (_) {
      // Tanpa internet atau GitHub sibuk: dicoba lagi saat aplikasi dibuka.
    } finally {
      client.close(force: true);
      _busy = false;
    }
  }

  Future<int?> _fetch(HttpClient client) async {
    final req = await client.getUrl(
      Uri.parse('https://api.github.com/repos/$_repo/releases?per_page=20'),
    );
    req.headers.set('accept', 'application/vnd.github+json');
    final res = await req.close();
    if (res.statusCode != 200) return null;
    return latestApkBuild(jsonDecode(await res.transform(utf8.decoder).join()));
  }

  /// Membuka unduhan APK terbaru di browser. False jika tidak bisa dibuka.
  Future<bool> download() async {
    final n = _latest;
    if (n == null) return false;
    try {
      await _native.invokeMethod(
        'openUrl',
        'https://github.com/$_repo/releases/download/build-$n/Couzee.apk',
      );
      return true;
    } catch (_) {
      return false;
    }
  }
}
