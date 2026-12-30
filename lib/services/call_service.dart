import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import 'app_state.dart';
import 'backend.dart';
import 'reconnector.dart';
import 'tones.dart';

enum CallPhase { idle, calling, ringing, active, ended, notReady, declined }

/// Tahap meminta izin berbagi layar di Android, untuk memilih layar yang
/// tampil: menunggu izin, menyiapkan siaran, atau izin tadi ditutup.
enum ShareStep { none, asking, starting, denied }

/// Satu panggilan peer-to-peer antara dua perangkat.
///
/// Tiga jalur media dibuat sejak awal (mid 0 suara, mid 1 wajah, mid 2 layar
/// game), jadi berbagi layar dan bertukar giliran cukup mengganti track
/// tanpa negosiasi ulang.
///
/// Jika Wi-Fi putus sebentar, panggilan disambung lagi tanpa menelepon ulang:
/// - sepupu juga punya fitur ini: jalur jaringan baru dirundingkan (ICE
///   restart) lewat dokumen panggilan yang sama;
/// - sepupu memakai versi lama (build 12 atau sebelumnya), yang menutup
///   panggilan sendiri setelah terputus: perangkat ini menelepon ulang
///   otomatis satu kali, dan sepupu cukup menekan "Jawab".
class CallService extends ChangeNotifier {
  CallService(this.backend);

  final Backend backend;
  static const _native = MethodChannel('couzee/native');

  CallPhase phase = CallPhase.idle;
  Role? sharer;
  String? _callId;

  final localFace = RTCVideoRenderer();
  final remoteFace = RTCVideoRenderer();
  final remoteScreen = RTCVideoRenderer();
  bool remoteFaceOn = false;
  bool remoteScreenOn = false;

  RTCPeerConnection? _pc;
  MediaStream? _localStream;
  MediaStream? _screenStream;
  RTCRtpTransceiver? _audioT, _faceT, _screenT;
  StreamSubscription? _callSub, _candSub;
  final _pendingCandidates = <(int, RTCIceCandidate)>[];
  Timer? _ringTimeout;

  // --- sambung ulang ---
  late final _reconnector = Reconnector(
    onAttempt: _requestNewPath,
    onGiveUp: () => hangUp(),
    onChanged: notifyListeners,
  );

  /// Penelepon selalu yang membuat tawaran jalur baru, supaya tidak bentrok.
  bool _isCaller = false;

  /// Sepupu memakai versi yang bisa ikut merundingkan jalur baru.
  bool _peerCanRestart = false;

  /// Nomor perundingan: 0 untuk sambungan pertama, naik setiap jalur baru.
  int _gen = 0;

  /// Nomor perundingan yang jawabannya/tawarannya sudah dipasang (-1: belum).
  int _remoteGen = -1;
  bool _everConnected = false;
  bool _redialing = false;
  bool _redialUsed = false;

  /// Naik setiap koneksi dibuang, agar pekerjaan lama yang tertunda berhenti.
  int _epoch = 0;
  bool _closing = false;
  Future<void> _signals = Future.value();

  /// true saat panggilan terputus dan sedang disambung lagi.
  bool get reconnecting => _reconnector.active;

  Role get me => backend.role;
  bool get iAmSharing => sharer == me || (reconnecting && _screenStream != null);
  bool get cousinSharing => sharer != null && sharer != me;

  /// true saat Couzee tampil sebagai jendela kecil di atas game (Android PiP).
  bool inPip = false;

  Future<void> init() async {
    if (Platform.isIOS) {
      // Panggilan video lewat speaker utama (atau Bluetooth), bukan speaker
      // telinga, dan pengaturan ini tetap dipakai saat suara WebRTC aktif.
      try {
        await Helper.setAppleAudioConfiguration(AppleAudioConfiguration(
          appleAudioCategory: AppleAudioCategory.playAndRecord,
          appleAudioCategoryOptions: {
            AppleAudioCategoryOption.defaultToSpeaker,
            AppleAudioCategoryOption.allowBluetooth,
            AppleAudioCategoryOption.allowBluetoothA2DP,
          },
          appleAudioMode: AppleAudioMode.videoChat,
        ));
      } catch (_) {}
    }
    _native.setMethodCallHandler((c) async {
      if (c.method == 'pipChanged') {
        inPip = c.arguments == true;
        if (inPip) markLeftForGame();
        notifyListeners();
      }
    });
    if (Platform.isAndroid) {
      try {
        androidSdk = await _native.invokeMethod<int>('androidSdk');
      } catch (_) {}
    }
    await localFace.initialize();
    await remoteFace.initialize();
    await remoteScreen.initialize();
    _callSub = backend.callDoc.snapshots().listen(_onCallDoc);
  }

  @override
  void dispose() {
    _callSub?.cancel();
    _hangupLocal();
    localFace.dispose();
    remoteFace.dispose();
    remoteScreen.dispose();
    super.dispose();
  }

  void _set(CallPhase p) {
    phase = p;
    if (p != CallPhase.active) shareStep = ShareStep.none;
    notifyListeners();
  }

  // ---------------------------------------------------------------- memanggil

  Future<void> call({required bool cousinOnline, required bool cousinIsIphone}) async {
    if (phase != CallPhase.idle && phase != CallPhase.ended) return;
    // iPhone tidak bisa dibunyikan dari server (tanpa akun Apple berbayar),
    // jadi panggilan ke iPhone hanya jalan jika aplikasinya sedang terbuka.
    if (cousinIsIphone && !cousinOnline) {
      _set(CallPhase.notReady);
      return;
    }
    _set(CallPhase.calling);
    _callId = DateTime.now().millisecondsSinceEpoch.toString();
    await _clearCandidates();
    await _openMedia();
    await _createPeer();
    // Nada tunggu baru dimulai setelah mikrofon aktif: di iPhone, menyalakan
    // mikrofon mengubah sesi suara dan bisa memindahkan nada ke speaker telinga.
    if (phase == CallPhase.calling) unawaited(Tones.outgoing());
    await _sendOffer();
    _ringTimeout = Timer(const Duration(seconds: 30), () {
      if (phase == CallPhase.calling) hangUp(state: 'missed');
    });
  }

  /// Menyiapkan tiga jalur media, lalu mengirim tawaran panggilan baru.
  Future<void> _sendOffer() async {
    _isCaller = true;
    _audioT = await _pc!.addTransceiver(
      track: _localStream!.getAudioTracks().first,
      kind: RTCRtpMediaType.RTCRtpMediaTypeAudio,
      init: RTCRtpTransceiverInit(direction: TransceiverDirection.SendRecv),
    );
    _faceT = await _pc!.addTransceiver(
      track: _localStream!.getVideoTracks().first,
      kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
      init: RTCRtpTransceiverInit(direction: TransceiverDirection.SendRecv),
    );
    _screenT = await _pc!.addTransceiver(
      kind: RTCRtpMediaType.RTCRtpMediaTypeVideo,
      init: RTCRtpTransceiverInit(direction: TransceiverDirection.SendRecv),
    );
    await _resumeScreenTrack();
    await _preferHardwareCodec();
    await _tuneSenders();
    final pc = _pc!;
    final offer = await pc.createOffer();
    await pc.setLocalDescription(offer);
    if (_pc != pc) return; // ditutup selagi menyiapkan
    await backend.callDoc.set({
      'id': _callId,
      'caller': me.name,
      'state': 'ringing',
      'sharer': _screenStream == null ? null : me.name,
      'offer': {'sdp': offer.sdp, 'type': offer.type},
      'answer': null,
      'at': FieldValue.serverTimestamp(),
      // Tanda untuk sepupu bahwa versi ini bisa merundingkan jalur baru.
      // Versi lama mengabaikannya.
      'reconnect': {me.name: 1},
    });
    if (_pc != pc) return;
    unawaited(backend.ring());
    _listenCandidates();
  }

  Future<void> accept() async {
    await Tones.stop();
    final snap = await backend.callDoc.get();
    final d = snap.data();
    if (d == null || d['state'] != 'ringing') return;
    await _openMedia();
    await _join(d);
    _set(CallPhase.active);
  }

  /// Menjawab panggilan di dokumen [d] memakai kamera dan mikrofon yang
  /// sudah terbuka.
  Future<void> _join(Map<String, dynamic> d) async {
    _callId = d['id'] as String;
    _isCaller = false;
    _readPeerVersion(d);
    await _createPeer();
    final offer = d['offer'] as Map<String, dynamic>;
    await _pc!.setRemoteDescription(RTCSessionDescription(offer['sdp'], offer['type']));
    _remoteGen = 0;
    final ts = await _pc!.getTransceivers();
    String? midOf(RTCRtpTransceiver t) => t.mid;
    _audioT = ts.firstWhere((t) => midOf(t) == '0');
    _faceT = ts.firstWhere((t) => midOf(t) == '1');
    _screenT = ts.firstWhere((t) => midOf(t) == '2');
    await _audioT!.sender.replaceTrack(_localStream!.getAudioTracks().first);
    await _faceT!.sender.replaceTrack(_localStream!.getVideoTracks().first);
    for (final t in [_audioT!, _faceT!, _screenT!]) {
      await t.setDirection(TransceiverDirection.SendRecv);
    }
    await _resumeScreenTrack();
    await _preferHardwareCodec();
    final pc = _pc!;
    final answer = await pc.createAnswer();
    await pc.setLocalDescription(answer);
    if (_pc != pc) throw StateError('panggilan sudah ditutup');
    await backend.callDoc.update({
      'answer': {'sdp': answer.sdp, 'type': answer.type},
      'state': 'active',
      'reconnect.${me.name}': 1,
      if (_screenStream != null) 'sharer': me.name,
    });
    _listenCandidates();
    _flushCandidates();
    await _tuneSenders();
  }

  Future<void> decline() => backend.callDoc.update({'state': 'declined'});

  Future<void> hangUp({String state = 'ended'}) async {
    if (phase == CallPhase.idle || _closing) return;
    unawaited(_announceEnd(_callId, state));
    await _hangupLocal();
    _set(state == 'ended' ? CallPhase.ended : CallPhase.idle);
  }

  /// Memberi tahu sepupu bahwa panggilan [id] selesai, tanpa menunggu: saat
  /// Wi-Fi mati, kiriman ini baru sampai setelah tersambung lagi.
  Future<void> _announceEnd(String? id, String state) async {
    if (id == null) return;
    // Untuk versi baru. Menyebut nomor panggilan, jadi aman walau terlambat
    // sampai saat sudah ada panggilan lain.
    unawaited(backend.callDoc.update({'endedId': id}).catchError((_) {}));
    // Untuk versi lama, yang hanya membaca 'state'.
    try {
      await backend.setCallState(id, state);
    } catch (e) {
      debugPrint('setCallState gagal: $e');
    }
  }

  void resetToIdle() => _set(CallPhase.idle);

  // ------------------------------------------------------------ berbagi layar

  /// Memulai berbagi seluruh layar (dan suara game) dari perangkat ini.
  /// Dipanggil setelah anak melihat layar panduan izin.
  /// Alasan singkat jika berbagi layar gagal, untuk ditampilkan ke anak/orang tua.
  String? shareError;

  ShareStep shareStep = ShareStep.none;

  /// true setelah anak meninggalkan Couzee selama berbagi. Saat kembali, yang
  /// ditawarkan adalah berhenti berbagi, bukan membuka game lagi.
  bool wentToGame = false;

  /// Roblox terpasang di perangkat ini (hanya diperiksa di Android).
  bool robloxInstalled = false;

  /// Versi Android perangkat ini (null di iPhone atau jika tidak terbaca).
  int? androidSdk;

  Future<bool> startSharing() async {
    shareError = null;
    wentToGame = false;
    if (_pc == null || _screenT == null) {
      shareError = 'panggilan belum tersambung';
      return false;
    }
    try {
      if (Platform.isAndroid) {
        // Urutan wajib Android 14: izin dulu, lalu layanan latar, lalu rekam.
        // fullScreenOnly: Android 14+ langsung memakai seluruh layar, jadi
        // anak tidak perlu memilih antara satu aplikasi dan seluruh layar.
        _setShareStep(ShareStep.asking);
        final allowed = await Helper.requestCapturePermission(fullScreenOnly: true);
        if (phase != CallPhase.active || _pc == null) {
          // Panggilan selesai selagi jendela izin terbuka.
          _setShareStep(ShareStep.none);
          shareError = 'panggilan sudah selesai';
          return false;
        }
        if (!allowed) {
          _setShareStep(ShareStep.denied);
          shareError = 'izin rekam layar tidak diberikan';
          return false;
        }
        _setShareStep(ShareStep.starting);
        try {
          robloxInstalled = await _native.invokeMethod<bool>('robloxInstalled') ?? false;
        } catch (_) {}
        await _native.invokeMethod('startCaptureService');
      }
      final constraints = <String, dynamic>{
        'video': Platform.isIOS
            ? {'deviceId': 'broadcast', 'mandatory': {'frameRate': Quality.screenFps}}
            : {
                'mandatory': {
                  'maxWidth': Quality.screenWidth,
                  'maxHeight': Quality.screenHeight,
                  'frameRate': Quality.screenFps,
                },
              },
        'audio': false,
      };
      _screenStream = await navigator.mediaDevices.getDisplayMedia(constraints);
      final track = _screenStream!.getVideoTracks().first;
      track.onEnded = () => stopSharing();
      await _screenT!.sender.replaceTrack(track);
      await _tuneSenders(sharing: true);
      if (Platform.isAndroid) {
        // Suara game (Android 10 ke atas) dicampur ke suara mic secara native.
        // Jika gagal, berbagi layar tetap jalan (suara game lewat mic).
        try {
          await _native.invokeMethod('startGameAudio');
        } catch (e) {
          debugPrint('startGameAudio gagal: $e');
        }
        await _native.invokeMethod('setPipWhileSharing', true);
      }
      await backend.callDoc.update({'sharer': me.name});
      _setShareStep(ShareStep.none);
      return true;
    } catch (e) {
      debugPrint('startSharing gagal: $e');
      final text = e.toString();
      shareError = text.length > 120 ? text.substring(0, 120) : text;
      await _stopScreenTracks();
      _setShareStep(ShareStep.none);
      return false;
    }
  }

  void _setShareStep(ShareStep s) {
    shareStep = s;
    notifyListeners();
  }

  /// Menutup layar "coba lagi" dan kembali ke panggilan.
  void cancelShareRetry() => _setShareStep(ShareStep.none);

  void markLeftForGame() {
    if (!iAmSharing || wentToGame) return;
    wentToGame = true;
    notifyListeners();
  }

  /// Membuka Roblox, atau layar utama tablet jika Roblox tidak terpasang.
  /// Wajah mengecil menjadi gelembung di atas game.
  Future<void> openGame() async {
    try {
      await _native.invokeMethod('openGame');
    } catch (e) {
      debugPrint('openGame gagal: $e');
    }
  }

  Future<void> stopSharing() async {
    await _stopScreenTracks();
    if (sharer == me || (sharer == null && reconnecting)) {
      try {
        await backend.callDoc.update({'sharer': null});
      } catch (_) {}
    }
  }

  Future<void> _stopScreenTracks() async {
    if (_screenStream == null) return;
    try {
      await _screenT?.sender.replaceTrack(null);
    } catch (_) {}
    for (final t in _screenStream!.getTracks()) {
      await t.stop();
    }
    await _screenStream!.dispose();
    _screenStream = null;
    if (Platform.isAndroid) {
      await _native.invokeMethod('stopGameAudio');
      await _native.invokeMethod('setPipWhileSharing', false);
      await _native.invokeMethod('stopCaptureService');
    }
  }

  // --------------------------------------------------------------- internal

  Future<void> _openMedia() async {
    _localStream = await navigator.mediaDevices.getUserMedia({
      'audio': {'echoCancellation': true, 'noiseSuppression': true},
      'video': {
        'facingMode': 'user',
        'mandatory': {
          'maxWidth': Quality.faceWidth,
          'maxHeight': Quality.faceHeight,
          'frameRate': Quality.faceFps,
        },
      },
    });
    localFace.srcObject = _localStream;
    // Suara lewat speaker (atau earphone Bluetooth jika tersambung),
    // bukan speaker telinga iPhone.
    try {
      await Helper.setSpeakerphoneOnButPreferBluetooth();
    } catch (_) {}
  }

  Future<void> _createPeer() async {
    _gen = 0;
    _remoteGen = -1;
    _everConnected = false;
    _pendingCandidates.clear();
    final epoch = _epoch;
    final ice = await backend.iceServers();
    final pc = await createPeerConnection({
      'iceServers': ice,
      'sdpSemantics': 'unified-plan',
      // Satu jalur jaringan untuk suara, wajah, dan game.
      'bundlePolicy': 'max-bundle',
      'rtcpMuxPolicy': 'require',
      // Tetap mencari jalur baru jika Wi-Fi sempat goyah.
      'continualGatheringPolicy': 'gather_continually',
    });
    if (epoch != _epoch) {
      // Panggilan sudah ditutup selagi menyiapkan koneksi.
      await pc.close();
      throw StateError('panggilan sudah ditutup');
    }
    _pc = pc;
    final callId = _callId;
    pc.onIceCandidate = (c) {
      if (c.candidate == null || _pc != pc) return;
      backend.callDoc.collection('candidates').add({
        'callId': callId,
        'gen': _gen,
        'from': me.name,
        'candidate': c.candidate,
        'sdpMid': c.sdpMid,
        'sdpMLineIndex': c.sdpMLineIndex,
      });
    };
    pc.onTrack = (e) {
      if (_pc != pc) return;
      final mid = e.transceiver?.mid;
      final stream = e.streams.isNotEmpty
          ? e.streams.first
          : null;
      if (mid == '1') {
        _attach(remoteFace, e.track, stream);
        remoteFaceOn = true;
      } else if (mid == '2') {
        _attach(remoteScreen, e.track, stream);
      }
      notifyListeners();
    };
    pc.onConnectionState = (s) {
      if (_pc != pc) return;
      switch (s) {
        case RTCPeerConnectionState.RTCPeerConnectionStateConnected:
          _everConnected = true;
          _redialUsed = false;
          _reconnector.reset();
        case RTCPeerConnectionState.RTCPeerConnectionStateDisconnected:
          if (_everConnected) _reconnector.weak();
        case RTCPeerConnectionState.RTCPeerConnectionStateFailed:
          // Belum pernah tersambung: jaringannya memang tidak cocok.
          _everConnected ? _reconnector.lost() : hangUp();
        default:
          break;
      }
    };
  }

  // ----------------------------------------------------------- sambung ulang

  void _readPeerVersion(Map<String, dynamic> d) {
    final caps = d['reconnect'];
    _peerCanRestart = caps is Map && caps[otherRole(me).name] != null;
  }

  /// Meminta jalur jaringan baru. Dengan sepupu versi lama tidak ada yang bisa
  /// dirundingkan: jalur lama ditunggu pulih, atau sepupu menutup panggilan
  /// dan [_redial] mengambil alih.
  void _requestNewPath() {
    if (!_peerCanRestart || _redialing) return;
    if (_isCaller) {
      _enqueue(_offerNewPath);
    } else {
      unawaited(backend.callDoc.update({
        'restartWant': {'id': _callId, 'gen': _gen + 1},
      }).catchError((_) {}));
    }
  }

  /// Pekerjaan perundingan dijalankan satu per satu.
  void _enqueue(Future<void> Function() job) {
    final epoch = _epoch;
    _signals = _signals.then((_) async {
      if (epoch != _epoch || _pc == null) return;
      try {
        await job();
      } catch (e) {
        // Percobaan berkala berikutnya akan mengulang.
        debugPrint('sambung ulang gagal: $e');
      }
    });
  }

  Future<void> _offerNewPath() async {
    final pc = _pc!;
    final id = _callId;
    final gen = ++_gen;
    await pc.restartIce();
    final offer = await pc.createOffer();
    await pc.setLocalDescription(offer);
    if (_pc != pc) return;
    // Tidak ditunggu: saat Wi-Fi mati, Firestore mengirimnya begitu tersambung.
    unawaited(backend.callDoc.update({
      'restartOffer': {'id': id, 'gen': gen, 'sdp': offer.sdp, 'type': offer.type},
    }).catchError((_) {}));
  }

  Future<void> _answerNewPath(int gen, Map<String, dynamic> offer) async {
    if (gen <= _gen) return;
    final pc = _pc!;
    final id = _callId;
    _gen = gen;
    await pc.setRemoteDescription(RTCSessionDescription(offer['sdp'], offer['type']));
    final answer = await pc.createAnswer();
    await pc.setLocalDescription(answer);
    if (_pc != pc) return;
    _remoteGen = gen;
    _flushCandidates();
    _reconnector.postponeRetry();
    unawaited(backend.callDoc.update({
      'restartAnswer': {'id': id, 'gen': gen, 'sdp': answer.sdp, 'type': answer.type},
    }).catchError((_) {}));
  }

  Future<void> _applyNewPath(int gen, Map<String, dynamic> answer) async {
    if (gen != _gen || _remoteGen == gen) return;
    final pc = _pc!;
    await pc.setRemoteDescription(RTCSessionDescription(answer['sdp'], answer['type']));
    if (_pc != pc) return;
    _remoteGen = gen;
    _flushCandidates();
    _reconnector.postponeRetry();
  }

  void _onRestartSignals(Map<String, dynamic> d) {
    Map<String, dynamic>? mine(String key) {
      final m = d[key];
      return m is Map && m['id'] == _callId ? Map<String, dynamic>.from(m) : null;
    }

    if (_isCaller) {
      final want = mine('restartWant');
      if (want != null && (want['gen'] as int) > _gen) {
        final gen = want['gen'] as int;
        _enqueue(() async {
          if (gen > _gen) await _offerNewPath();
        });
      }
      final answer = mine('restartAnswer');
      if (answer != null) _enqueue(() => _applyNewPath(answer['gen'] as int, answer));
    } else {
      final offer = mine('restartOffer');
      if (offer != null) _enqueue(() => _answerNewPath(offer['gen'] as int, offer));
    }
  }

  /// Sepupu versi lama sudah menutup panggilan karena terputus. Telepon ulang
  /// sekali tanpa mengubah layar di sini; kamera dan siaran game tetap jalan.
  Future<void> _redial() async {
    _redialing = true;
    _redialUsed = true;
    _reconnector.waitFor(const Duration(seconds: 40));
    _callId = DateTime.now().millisecondsSinceEpoch.toString();
    final closed = _closePeer();
    final epoch = _epoch;
    try {
      await closed;
      await _clearCandidates();
      if (epoch != _epoch) return;
      await _createPeer();
      await _sendOffer();
    } catch (e) {
      debugPrint('telepon ulang gagal: $e');
      if (epoch == _epoch) await hangUp();
    }
  }

  /// Sepupu menelepon lagi padahal di sini panggilannya masih berlangsung
  /// (di sana sudah terputus): langsung disambung, anak tidak perlu menjawab.
  Future<void> _rejoin(Map<String, dynamic> d) async {
    _redialing = false;
    _callId = d['id'] as String;
    _reconnector.waitFor(const Duration(seconds: 40));
    final closed = _closePeer();
    final epoch = _epoch;
    try {
      await closed;
      if (epoch != _epoch) return;
      await _join(d);
    } catch (e) {
      debugPrint('sambung ke panggilan baru gagal: $e');
      if (epoch == _epoch) await hangUp();
    }
  }

  /// Memasang lagi siaran game yang masih berjalan ke koneksi baru.
  Future<void> _resumeScreenTrack() async {
    final track = _screenStream?.getVideoTracks().firstOrNull;
    if (track != null) await _screenT!.sender.replaceTrack(track);
  }

  /// Membuang koneksi saja; kamera, mikrofon, dan siaran game dibiarkan.
  Future<void> _closePeer() async {
    _epoch++;
    final pc = _pc;
    _pc = null;
    _audioT = _faceT = _screenT = null;
    remoteFace.srcObject = null;
    remoteScreen.srcObject = null;
    remoteFaceOn = false;
    final sub = _candSub;
    _candSub = null;
    await sub?.cancel();
    await pc?.close();
  }

  Future<void> _attach(RTCVideoRenderer r, MediaStreamTrack track, MediaStream? s) async {
    if (s != null) {
      r.srcObject = s;
    } else {
      final ms = await createLocalMediaStream('remote-${track.id}');
      await ms.addTrack(track);
      r.srcObject = ms;
    }
  }

  /// Mengutamakan H.264. iPhone dan tablet sama-sama punya chip khusus
  /// H.264, jadi video dikodekan oleh perangkat keras: lebih ringan, lebih
  /// dingin, dan frame tidak tersendat. VP8 tetap jadi cadangan.
  Future<void> _preferHardwareCodec() async {
    try {
      final caps = await getRtpSenderCapabilities('video');
      final codecs = caps.codecs ?? <RTCRtpCodecCapability>[];
      bool isH264(RTCRtpCodecCapability c) => c.mimeType.toLowerCase() == 'video/h264';
      int rank(RTCRtpCodecCapability c) {
        if (!isH264(c)) return c.mimeType.toLowerCase() == 'video/vp8' ? 2 : 3;
        final fmtp = c.sdpFmtpLine ?? '';
        // packetization-mode=1 + profil dasar paling cocok di semua perangkat.
        return fmtp.contains('packetization-mode=1') && fmtp.contains('42e0') ? 0 : 1;
      }
      if (!codecs.any(isH264)) return;
      final ordered = [...codecs]..sort((a, b) => rank(a).compareTo(rank(b)));
      for (final t in [_faceT, _screenT]) {
        await t?.setCodecPreferences(ordered);
      }
    } catch (e) {
      debugPrint('preferHardwareCodec gagal: $e');
    }
  }

  /// Mengatur kualitas kirim. Layar game: utamakan gerakan mulus (frame tetap
  /// tinggi, resolusi boleh turun saat jaringan lambat). Wajah: dikirim lebih
  /// ringan saat ada yang berbagi game, karena hanya tampil kecil.
  Future<void> _tuneSenders({bool? sharing}) async {
    final gameOn = sharing ?? sharer != null;
    Future<void> apply(RTCRtpTransceiver? t, RTCRtpEncoding enc, RTCDegradationPreference pref) async {
      final sender = t?.sender;
      if (sender == null) return;
      try {
        await sender.setParameters(RTCRtpParameters(
          encodings: [enc],
          degradationPreference: pref,
        ));
      } catch (e) {
        debugPrint('tuneSenders gagal: $e');
      }
    }

    await apply(
      _faceT,
      RTCRtpEncoding(
        active: true,
        maxBitrate: gameOn ? Quality.faceWhileSharingBitrate : Quality.faceMaxBitrate,
        maxFramerate: gameOn ? Quality.faceWhileSharingFps : Quality.faceFps,
        scaleResolutionDownBy: gameOn ? Quality.faceWhileSharingScale : 1.0,
        numTemporalLayers: null,
      ),
      RTCDegradationPreference.BALANCED,
    );
    await apply(
      _screenT,
      RTCRtpEncoding(
        active: true,
        maxBitrate: Quality.screenMaxBitrate,
        minBitrate: Quality.screenMinBitrate,
        maxFramerate: Quality.screenFps,
        // iPhone: ekstensi siaran sudah mengecilkan ke lebar 960 px.
        // Tablet: layar 1920x1200 direkam penuh, dikirim sekitar 1280x800.
        scaleResolutionDownBy: Platform.isIOS ? 1.0 : 1.5,
        numTemporalLayers: null,
      ),
      RTCDegradationPreference.MAINTAIN_FRAMERATE,
    );
  }

  void _listenCandidates() {
    _candSub?.cancel();
    _candSub = backend.callDoc
        .collection('candidates')
        .where('callId', isEqualTo: _callId)
        .snapshots()
        .listen((q) {
      for (final ch in q.docChanges) {
        if (ch.type != DocumentChangeType.added) continue;
        final d = ch.doc.data()!;
        if (d['from'] == me.name) continue;
        final c = RTCIceCandidate(d['candidate'], d['sdpMid'], d['sdpMLineIndex']);
        // Versi lama tidak menulis 'gen'; di sana selalu perundingan pertama.
        _pendingCandidates.add(((d['gen'] as int?) ?? 0, c));
      }
      _flushCandidates();
    });
  }

  /// Memasang alamat jaringan sepupu untuk perundingan yang sedang berlaku.
  /// Yang untuk perundingan berikutnya disimpan dulu, yang usang dibuang.
  void _flushCandidates() {
    for (final (gen, c) in _pendingCandidates) {
      if (gen == _remoteGen) _pc?.addCandidate(c);
    }
    _pendingCandidates.removeWhere((e) => e.$1 <= _remoteGen);
  }

  Future<void> _clearCandidates() async {
    final old = await backend.callDoc.collection('candidates').get();
    for (final d in old.docs) {
      await d.reference.delete();
    }
  }

  Future<void> _onCallDoc(DocumentSnapshot<Map<String, dynamic>> snap) async {
    final d = snap.data();
    if (d == null || _closing) return;
    final state = d['state'] as String?;
    final caller = roleFromName(d['caller'] as String?);
    final id = d['id'] as String?;
    final ended = state == 'ended' || state == 'missed' || (id != null && d['endedId'] == id);
    final newSharer = ended ? null : roleFromName(d['sharer'] as String?);
    final mine = id == _callId;
    if (mine) _readPeerVersion(d);

    // Sepupu versi lama menutup panggilan karena terputus, bukan karena
    // anaknya menekan "Tutup": siaran game di sini jangan ikut berhenti.
    if (ended && mine && phase == CallPhase.active && reconnecting &&
        !_peerCanRestart && !_redialing && !_redialUsed) {
      await _redial();
      return;
    }

    if (newSharer != sharer) {
      sharer = newSharer;
      remoteScreenOn = cousinSharing;
      // Hanya satu layar game yang tampil: jika sepupu mulai berbagi,
      // siaran di perangkat ini berhenti sendiri.
      if (cousinSharing && _screenStream != null) unawaited(_stopScreenTracks());
      unawaited(_tuneSenders());
      notifyListeners();
    }

    final at = (d['at'] as Timestamp?)?.toDate();
    final fresh = at == null || DateTime.now().difference(at) < const Duration(seconds: 40);

    if (state == 'ringing' && !ended && caller != me && fresh && phase == CallPhase.idle) {
      _callId = id;
      _set(CallPhase.ringing);
    } else if (state == 'ringing' && !ended && caller != me && fresh &&
        phase == CallPhase.active && !mine) {
      await _rejoin(d);
    } else if (state == 'active' && !ended && caller == me && mine &&
        (phase == CallPhase.calling || _redialing)) {
      _ringTimeout?.cancel();
      if (_redialing) {
        _redialing = false;
        _reconnector.waitFor(const Duration(seconds: 40));
      }
      final a = d['answer'] as Map<String, dynamic>;
      await _pc?.setRemoteDescription(RTCSessionDescription(a['sdp'], a['type']));
      _remoteGen = 0;
      _flushCandidates();
      await _tuneSenders();
      _set(CallPhase.active);
    } else if (state == 'declined' && mine && (phase == CallPhase.calling || _redialing)) {
      await _hangupLocal();
      _set(CallPhase.declined);
    } else if (ended && mine && phase != CallPhase.idle && phase != CallPhase.ended) {
      await _hangupLocal();
      _set(phase == CallPhase.ringing ? CallPhase.idle : CallPhase.ended);
    } else if (state == 'active' && mine && phase == CallPhase.active && _peerCanRestart) {
      _onRestartSignals(d);
    }
  }

  Future<void> _hangupLocal() async {
    _closing = true;
    try {
      await _releaseCall();
    } finally {
      _closing = false;
    }
  }

  Future<void> _releaseCall() async {
    _ringTimeout?.cancel();
    _epoch++;
    _redialing = false;
    _redialUsed = false;
    _reconnector.reset();
    await _stopScreenTracks();
    for (final t in _localStream?.getTracks() ?? <MediaStreamTrack>[]) {
      await t.stop();
    }
    await _localStream?.dispose();
    _localStream = null;
    await _closePeer();
    localFace.srcObject = null;
    remoteScreenOn = false;
    sharer = null;
  }
}
