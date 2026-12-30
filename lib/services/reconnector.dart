import 'dart:async';

/// Mengatur kapan panggilan yang terputus dicoba sambung lagi dan kapan
/// menyerah. Tidak tahu apa pun soal WebRTC atau Firestore, hanya waktu.
class Reconnector {
  Reconnector({
    required this.onAttempt,
    required this.onGiveUp,
    required this.onChanged,
  });

  /// Dipanggil saat perlu mencoba jalur baru: sekali di awal, lalu berkala.
  final void Function() onAttempt;

  /// Dipanggil saat sudah terlalu lama terputus.
  final void Function() onGiveUp;
  final void Function() onChanged;

  /// Gangguan lebih singkat dari ini biasanya pulih sendiri.
  static const grace = Duration(seconds: 3);
  static const retryEvery = Duration(seconds: 20);

  /// Cukup untuk Wi-Fi yang putus sebentar atau router yang dinyalakan ulang.
  static const giveUpAfter = Duration(minutes: 2);

  bool _active = false;
  Timer? _grace, _retry, _giveUp;

  /// true selama anak melihat tulisan "Menyambung lagi...".
  bool get active => _active;

  /// Sambungan goyah: tunggu sebentar sebelum bertindak.
  void weak() {
    if (_active) return;
    _grace ??= Timer(grace, lost);
  }

  /// Sambungan benar-benar terputus.
  void lost() {
    _grace?.cancel();
    _grace = null;
    if (_active) return;
    _active = true;
    _giveUp = Timer(giveUpAfter, onGiveUp);
    onChanged();
    _attempt();
  }

  void _attempt() {
    postponeRetry();
    onAttempt();
  }

  /// Percobaan terakhir baru saja maju; beri waktu sebelum mengulang.
  void postponeRetry() {
    _retry?.cancel();
    _retry = _active ? Timer(retryEvery, _attempt) : null;
  }

  /// Menunggu sepupu lewat panggilan baru: tanpa percobaan berkala, dengan
  /// batas waktu sendiri.
  void waitFor(Duration limit) {
    _cancelTimers();
    final changed = !_active;
    _active = true;
    _giveUp = Timer(limit, onGiveUp);
    if (changed) onChanged();
  }

  /// Tersambung lagi, atau panggilan selesai.
  void reset() {
    _cancelTimers();
    if (!_active) return;
    _active = false;
    onChanged();
  }

  void _cancelTimers() {
    _grace?.cancel();
    _retry?.cancel();
    _giveUp?.cancel();
    _grace = _retry = _giveUp = null;
  }
}
