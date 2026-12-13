import 'package:flutter/services.dart';

/// Nada di dalam aplikasi: dering saat ada panggilan masuk, dan nada tunggu
/// saat sedang menelepon. Suaranya dibuat sendiri (scripts/make_ringtones.py),
/// jadi gratis dan bebas lisensi.
///
/// Diputar secara native (MediaPlayer di Android, AVAudioPlayer di iPhone)
/// supaya tidak mengganggu sesi suara panggilan video.
class Tones {
  static const _ch = MethodChannel('couzee/tones');
  static String? _playing;

  static Future<void> incoming() => _play('incoming');

  static Future<void> outgoing() => _play('outgoing');

  static Future<void> _play(String kind) async {
    if (_playing == kind) return;
    _playing = kind;
    try {
      await _ch.invokeMethod('play', kind);
    } catch (_) {
      _playing = null;
    }
  }

  static Future<void> stop() async {
    if (_playing == null) return;
    _playing = null;
    try {
      await _ch.invokeMethod('stop');
    } catch (_) {}
  }
}
