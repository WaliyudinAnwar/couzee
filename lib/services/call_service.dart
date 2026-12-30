import 'dart:async';
import 'dart:io';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/services.dart';
import 'package:flutter_webrtc/flutter_webrtc.dart';
import 'package:material_ui/material_ui.dart';

import '../config.dart';
import 'app_state.dart';
import 'backend.dart';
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
  final _pendingCandidates = <RTCIceCandidate>[];
  bool _remoteSet = false;
  Timer? _ringTimeout;

  Role get me => backend.role;
  bool get iAmSharing => sharer == me;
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
    await _createPeer();
    // Nada tunggu baru dimulai setelah mikrofon aktif: di iPhone, menyalakan
    // mikrofon mengubah sesi suara dan bisa memindahkan nada ke speaker telinga.
    if (phase == CallPhase.calling) unawaited(Tones.outgoing());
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
    await _preferHardwareCodec();
    await _tuneSenders();
    final offer = await _pc!.createOffer();
    await _pc!.setLocalDescription(offer);
    await backend.callDoc.set({
      'id': _callId,
      'caller': me.name,
      'state': 'ringing',
      'sharer': null,
      'offer': {'sdp': offer.sdp, 'type': offer.type},
      'answer': null,
      'at': FieldValue.serverTimestamp(),
    });
    unawaited(backend.ring());
    _listenCandidates();
    _ringTimeout = Timer(const Duration(seconds: 30), () {
      if (phase == CallPhase.calling) hangUp(state: 'missed');
    });
  }

  Future<void> accept() async {
    await Tones.stop();
    final snap = await backend.callDoc.get();
    final d = snap.data();
    if (d == null || d['state'] != 'ringing') return;
    _callId = d['id'] as String;
    await _createPeer();
    final offer = d['offer'] as Map<String, dynamic>;
    await _pc!.setRemoteDescription(RTCSessionDescription(offer['sdp'], offer['type']));
    _remoteSet = true;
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
    await _preferHardwareCodec();
    final answer = await _pc!.createAnswer();
    await _pc!.setLocalDescription(answer);
    await backend.callDoc.update({
      'answer': {'sdp': answer.sdp, 'type': answer.type},
      'state': 'active',
    });
    _listenCandidates();
    _flushCandidates();
    await _tuneSenders();
    _set(CallPhase.active);
  }

  Future<void> decline() => backend.callDoc.update({'state': 'declined'});

  Future<void> hangUp({String state = 'ended'}) async {
    if (phase == CallPhase.idle) return;
    try {
      await backend.callDoc.update({'state': state});
    } catch (_) {}
    await _hangupLocal();
    _set(state == 'ended' ? CallPhase.ended : CallPhase.idle);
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
    if (sharer == me) {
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

  Future<void> _createPeer() async {
    _remoteSet = false;
    _pendingCandidates.clear();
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
    final ice = await backend.iceServers();
    _pc = await createPeerConnection({
      'iceServers': ice,
      'sdpSemantics': 'unified-plan',
      // Satu jalur jaringan untuk suara, wajah, dan game.
      'bundlePolicy': 'max-bundle',
      'rtcpMuxPolicy': 'require',
      // Tetap mencari jalur baru jika Wi-Fi sempat goyah.
      'continualGatheringPolicy': 'gather_continually',
    });
    _pc!.onIceCandidate = (c) {
      if (c.candidate == null) return;
      backend.callDoc.collection('candidates').add({
        'callId': _callId,
        'from': me.name,
        'candidate': c.candidate,
        'sdpMid': c.sdpMid,
        'sdpMLineIndex': c.sdpMLineIndex,
      });
    };
    _pc!.onTrack = (e) {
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
    _pc!.onConnectionState = (s) {
      if (s == RTCPeerConnectionState.RTCPeerConnectionStateFailed) {
        hangUp();
      }
    };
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
        if (_remoteSet) {
          _pc?.addCandidate(c);
        } else {
          _pendingCandidates.add(c);
        }
      }
    });
  }

  void _flushCandidates() {
    for (final c in _pendingCandidates) {
      _pc?.addCandidate(c);
    }
    _pendingCandidates.clear();
  }

  Future<void> _clearCandidates() async {
    final old = await backend.callDoc.collection('candidates').get();
    for (final d in old.docs) {
      await d.reference.delete();
    }
  }

  Future<void> _onCallDoc(DocumentSnapshot<Map<String, dynamic>> snap) async {
    final d = snap.data();
    if (d == null) return;
    final state = d['state'] as String?;
    final caller = roleFromName(d['caller'] as String?);
    final id = d['id'] as String?;
    final newSharer = roleFromName(d['sharer'] as String?);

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

    if (state == 'ringing' && caller != me && fresh && phase == CallPhase.idle) {
      _callId = id;
      _set(CallPhase.ringing);
    } else if (state == 'active' && caller == me && phase == CallPhase.calling && id == _callId) {
      _ringTimeout?.cancel();
      final a = d['answer'] as Map<String, dynamic>;
      await _pc?.setRemoteDescription(RTCSessionDescription(a['sdp'], a['type']));
      _remoteSet = true;
      _flushCandidates();
      await _tuneSenders();
      _set(CallPhase.active);
    } else if (state == 'declined' && phase == CallPhase.calling && id == _callId) {
      await _hangupLocal();
      _set(CallPhase.declined);
    } else if ((state == 'ended' || state == 'missed') && id == _callId &&
        phase != CallPhase.idle && phase != CallPhase.ended) {
      await _hangupLocal();
      _set(phase == CallPhase.ringing ? CallPhase.idle : CallPhase.ended);
    }
  }

  Future<void> _hangupLocal() async {
    _ringTimeout?.cancel();
    await _candSub?.cancel();
    _candSub = null;
    await _stopScreenTracks();
    for (final t in _localStream?.getTracks() ?? <MediaStreamTrack>[]) {
      await t.stop();
    }
    await _localStream?.dispose();
    _localStream = null;
    await _pc?.close();
    _pc = null;
    localFace.srcObject = null;
    remoteFace.srcObject = null;
    remoteScreen.srcObject = null;
    remoteFaceOn = false;
    remoteScreenOn = false;
    sharer = null;
  }
}
