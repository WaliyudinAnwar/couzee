import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:couzee/services/app_state.dart';
import 'package:couzee/services/backend.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

typedef Json = Map<String, dynamic>;

/// Dunia tiruan untuk dua perangkat: Firestore di memori (dengan antrean saat
/// mati jaringan) dan mesin WebRTC tiruan di balik saluran native.
class World {
  World(this.messenger) {
    _installNative();
  }

  final TestDefaultBinaryMessenger messenger;
  final log = <String>[];

  // ------------------------------------------------------------- Firestore

  Json? serverDoc;
  final serverCandidates = <Json>[];
  final clients = <Role, FakeBackend>{};

  FakeBackend client(Role role) => clients[role] = FakeBackend(this, role);

  void broadcast() {
    for (final c in clients.values) {
      if (c.online) c.sync();
    }
  }

  // ---------------------------------------------------------------- WebRTC

  final pcs = <String, FakePc>{};
  int _ids = 0;
  final _streams = <String>{};
  int get openCameras => _streams.where((s) => s.startsWith('cam')).length;
  int get openScreens => _streams.where((s) => s.startsWith('screen')).length;

  FakePc? livePc(Role r) => pcs.values.where((p) => p.role == r && !p.closed).lastOrNull;

  /// Jalur antara kedua perangkat putus. Alamat lama tidak berlaku lagi
  /// setelahnya, jadi hanya perundingan baru yang bisa menyambungkan.
  void dropLink() {
    linkUp = false;
    for (final p in pcs.values.where((p) => p.state == 'connected')) {
      p.deadUfrag = p.local;
      p.weakTimer = Timer(const Duration(seconds: 5), () => p.emitState('disconnected'));
      p.failTimer = Timer(const Duration(seconds: 20), () => p.emitState('failed'));
    }
  }

  bool linkUp = true;

  void restoreLink() {
    linkUp = true;
    tryConnect();
  }

  /// Wi-Fi goyah sebentar: alamat tetap sama dan jalur lama pulih.
  void healOldPath() {
    for (final p in pcs.values) {
      p.deadUfrag = null;
    }
    restoreLink();
  }

  void tryConnect() {
    if (!linkUp) return;
    for (final a in pcs.values.toList()) {
      for (final b in pcs.values.toList()) {
        if (a.role == b.role || a.closed || b.closed) continue;
        final matched = a.local != null && a.local == b.remote && b.local != null && b.local == a.remote;
        if (!matched || a.deadUfrag == a.local) continue;
        if (!a.candidates.contains(a.remote) || !b.candidates.contains(b.remote)) continue;
        a.connect();
        b.connect();
      }
    }
  }

  void dispose() {
    for (final p in pcs.values) {
      p.cancelTimers();
    }
  }

  static Json _track(String id, String kind) =>
      {'id': id, 'label': id, 'kind': kind, 'enabled': true, 'settings': {}};
  static Json _params() => {
    'transactionId': '',
    'encodings': [],
    'headerExtensions': [],
    'codecs': [],
    'rtcp': {'cname': '', 'reducedSize': true},
  };
  static Json _transceiver(String pc, int mid) => {
    'transceiverId': '$pc-t$mid',
    'mid': '$mid',
    'direction': 'sendrecv',
    'sender': {
      'senderId': '$pc-s$mid',
      'track': {},
      'rtpParameters': _params(),
      'ownsTrack': false,
    },
    'receiver': {
      'receiverId': '$pc-r$mid',
      'track': _track('$pc-remote$mid', mid == 0 ? 'audio' : 'video'),
      'rtpParameters': _params(),
    },
  };

  void _stream(String name, void Function(MockStreamHandlerEventSink)? onListen) {
    messenger.setMockStreamHandler(
      EventChannel(name),
      MockStreamHandler.inline(onListen: (_, sink) {
        onListen?.call(sink);
      }),
    );
  }

  void _installNative() {
    for (final name in ['couzee/native', 'couzee/tones']) {
      messenger.setMockMethodCallHandler(MethodChannel(name), (_) async => null);
    }
    _stream('FlutterWebRTC.Event', null);
    messenger.setMockMethodCallHandler(const MethodChannel('FlutterWebRTC.Method'), (c) async {
      final a = c.arguments is Map ? c.arguments as Map : const {};
      final pc = pcs[a['peerConnectionId']];
      switch (c.method) {
        case 'createVideoRenderer':
          final id = ++_ids;
          _stream('FlutterWebRTC/Texture$id', null);
          return {'textureId': id};
        case 'getUserMedia':
          final id = 'cam${++_ids}';
          _streams.add(id);
          return {
            'streamId': id,
            'audioTracks': [_track('$id-a', 'audio')],
            'videoTracks': [_track('$id-v', 'video')],
          };
        case 'getDisplayMedia':
          final id = 'screen${++_ids}';
          _streams.add(id);
          return {'streamId': id, 'audioTracks': [], 'videoTracks': [_track('$id-v', 'video')]};
        case 'streamDispose':
          _streams.remove(a['streamId']);
          return null;
        case 'createPeerConnection':
          final id = 'pc${++_ids}';
          final role = (a['configuration']['iceServers'] as List).first['urls'] as String;
          final p = pcs[id] = FakePc(this, id, Role.values.byName(role));
          _stream('FlutterWebRTC/peerConnectionEvent$id', (s) => p.sink = s);
          return {'peerConnectionId': id};
        case 'addTransceiver':
          return _transceiver(pc!.id, pc.transceivers++);
        case 'getTransceivers':
          return {'transceivers': [for (var i = 0; i < 3; i++) _transceiver(pc!.id, i)]};
        case 'restartIce':
          pc!.restart = true;
          return null;
        case 'createOffer':
        case 'createAnswer':
          return {'sdp': pc!.nextUfrag(c.method == 'createAnswer'), 'type': c.method == 'createOffer' ? 'offer' : 'answer'};
        case 'setLocalDescription':
          pc!.setLocal(a['description']['sdp'] as String);
          return null;
        case 'setRemoteDescription':
          pc!.setRemote(a['description']['sdp'] as String);
          return null;
        case 'addCandidate':
          final u = a['candidate']['candidate'] as String;
          if (u != pc!.remote) log.add('kandidat salah: $u, seharusnya ${pc.remote}');
          pc.candidates.add(u);
          tryConnect();
          return null;
        case 'rtpSenderReplaceTrack':
          pc?.sending[(a['rtpSenderId'] as String).split('-s').last] = a['trackId'] as String;
          return null;
        case 'getRtpSenderCapabilities':
          return {'codecs': [], 'headerExtensions': [], 'fecMechanisms': []};
        case 'rtpSenderSetParameters':
          return {'result': true};
        case 'peerConnectionClose':
          pc!.close();
          return null;
        default:
          return null;
      }
    });
  }
}

class FakePc {
  FakePc(this.world, this.id, this.role);

  final World world;
  final String id;
  final Role role;
  MockStreamHandlerEventSink? sink;
  String state = 'new';
  bool closed = false;
  bool restart = false;
  int transceivers = 0;
  int _n = 0;
  String? local, remote, deadUfrag, _answered;
  final candidates = <String>{};
  final sending = <String, String>{};
  Timer? weakTimer, failTimer;

  /// Nama ICE hanya berganti pada sambungan pertama atau setelah ICE restart
  /// (di sisi penjawab: saat tawaran membawa nama baru).
  String nextUfrag(bool answer) {
    final fresh = local == null || (answer ? _answered != remote : restart);
    if (answer) _answered = remote;
    restart = false;
    return fresh ? '$id-u${++_n}' : local!;
  }

  void setLocal(String ufrag) {
    final changed = ufrag != local;
    local = ufrag;
    if (changed) {
      scheduleMicrotask(() {
        if (closed) return;
        sink?.success({
          'event': 'onCandidate',
          'candidate': {'candidate': ufrag, 'sdpMid': '0', 'sdpMLineIndex': 0},
        });
      });
    }
    world.tryConnect();
  }

  void setRemote(String ufrag) {
    remote = ufrag;
    world.tryConnect();
  }

  void connect() {
    cancelTimers();
    if (state != 'connected') emitState('connected');
  }

  void emitState(String s) {
    if (closed) return;
    state = s;
    sink?.success({'event': 'peerConnectionState', 'state': s});
  }

  void cancelTimers() {
    weakTimer?.cancel();
    failTimer?.cancel();
  }

  void close() {
    cancelTimers();
    closed = true;
    state = 'closed';
  }
}

class _Pending {
  _Pending(this.apply, this.done);
  final void Function() apply;
  final Completer<void> done;
}

class FakeBackend implements Backend {
  FakeBackend(this.world, this.role);

  final World world;
  @override
  final Role role;
  bool online = true;
  int rings = 0;

  Json? _view;
  int _seen = 0;
  final _pending = <_Pending>[];
  final _docs = StreamController<DocumentSnapshot<Json>>.broadcast();
  final _cands = StreamController<List<Json>>.broadcast();

  void sync() {
    _view = world.serverDoc == null ? null : _copy(world.serverDoc!);
    _docs.add(_Snap(_view));
    _cands.add(world.serverCandidates.sublist(_seen.clamp(0, world.serverCandidates.length)));
    _seen = world.serverCandidates.length;
  }

  void goOffline() => online = false;

  void goOnline() {
    online = true;
    sync();
    for (final p in _pending.toList()) {
      p.apply();
      p.done.complete();
    }
    _pending.clear();
    world.broadcast();
  }

  Future<void> write(void Function() apply, [void Function()? local]) {
    if (online) {
      apply();
      world.broadcast();
      return Future.value();
    }
    // Seperti Firestore: pendengar lokal langsung tahu, server menyusul.
    if (local != null) {
      local();
      _docs.add(_Snap(_view));
    }
    final p = _Pending(apply, Completer());
    _pending.add(p);
    return p.done.future;
  }

  static Json _copy(Json m) =>
      m.map((k, v) => MapEntry(k, v is Map ? _copy(Map<String, dynamic>.from(v)) : v));

  static Json _merge(Json? old, Map<Object, Object?> changes) {
    final out = _copy(old!);
    changes.forEach((k, v) {
      final path = (k as String).split('.');
      Json at = out;
      for (final p in path.take(path.length - 1)) {
        at = (at[p] ??= <String, dynamic>{}) as Json;
      }
      at[path.last] = v is Map ? _copy(Map<String, dynamic>.from(v)) : v;
    });
    return out;
  }

  @override
  late final DocumentReference<Json> callDoc = _Doc(this);

  @override
  Future<void> ring() async => rings++;

  @override
  Future<List<Json>> iceServers() async => [
    {'urls': role.name},
  ];

  @override
  Future<void> setCallState(String id, String state) async {
    if (!online) throw StateError('offline');
    if (world.serverDoc?['id'] == id) {
      await write(() => world.serverDoc = _merge(world.serverDoc, {'state': state}));
    }
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

// ignore: subtype_of_sealed_class
class _Doc implements DocumentReference<Json> {
  _Doc(this.b);
  final FakeBackend b;

  @override
  Stream<DocumentSnapshot<Json>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) => b._docs.stream;

  @override
  Future<DocumentSnapshot<Json>> get([GetOptions? options]) async =>
      _Snap(b.online ? b.world.serverDoc : b._view);

  @override
  Future<void> set(Json data, [SetOptions? options]) {
    final clean = data.map((k, v) => MapEntry(k, v is FieldValue ? Timestamp.now() : v));
    return b.write(
      () => b.world.serverDoc = FakeBackend._copy(clean),
      () => b._view = FakeBackend._copy(clean),
    );
  }

  @override
  Future<void> update(Map<Object, Object?> data) => b.write(
    () => b.world.serverDoc = FakeBackend._merge(b.world.serverDoc, data),
    () => b._view = FakeBackend._merge(b._view, data),
  );

  @override
  CollectionReference<Json> collection(String path) => _Candidates(b, null);

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

// ignore: subtype_of_sealed_class
class _Candidates implements CollectionReference<Json> {
  _Candidates(this.b, this.callId);
  final FakeBackend b;
  final String? callId;

  @override
  Future<DocumentReference<Json>> add(Json data) async {
    await b.write(() => b.world.serverCandidates.add(data));
    return b.callDoc;
  }

  @override
  Query<Json> where(Object field, {Object? isEqualTo, Object? isNotEqualTo, Object? isLessThan,
    Object? isLessThanOrEqualTo, Object? isGreaterThan, Object? isGreaterThanOrEqualTo,
    Object? arrayContains, Iterable<Object?>? arrayContainsAny, Iterable<Object?>? whereIn,
    Iterable<Object?>? whereNotIn, bool? isNull}) => _Candidates(b, isEqualTo as String?);

  @override
  Future<QuerySnapshot<Json>> get([GetOptions? options]) async => _Added(const []);

  @override
  Stream<QuerySnapshot<Json>> snapshots({
    bool includeMetadataChanges = false,
    ListenSource source = ListenSource.defaultSource,
  }) {
    bool ours(Json c) => c['callId'] == callId;
    late final StreamController<QuerySnapshot<Json>> out;
    StreamSubscription<List<Json>>? sub;
    out = StreamController(
      onListen: () {
        out.add(_Added(b.world.serverCandidates.take(b._seen).where(ours).toList()));
        sub = b._cands.stream.listen((l) => out.add(_Added(l.where(ours).toList())));
      },
      onCancel: () => sub?.cancel(),
    );
    return out.stream;
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Added implements QuerySnapshot<Json> {
  _Added(this.items);
  final List<Json> items;

  @override
  List<QueryDocumentSnapshot<Json>> get docs => const [];

  @override
  List<DocumentChange<Json>> get docChanges => [for (final i in items) _Change(i)];

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Change implements DocumentChange<Json> {
  _Change(this.data);
  final Json data;

  @override
  DocumentChangeType get type => DocumentChangeType.added;

  @override
  DocumentSnapshot<Json> get doc => _Snap(data);

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

// ignore: subtype_of_sealed_class
class _Snap implements DocumentSnapshot<Json> {
  _Snap(this._data);
  final Json? _data;

  @override
  Json? data() => _data;

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}
