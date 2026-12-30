import 'dart:async';
import 'dart:io';

import 'package:firebase_core/firebase_core.dart';
import 'package:material_ui/material_ui.dart';
import 'package:wakelock_plus/wakelock_plus.dart';

import 'config.dart';
import 'screens/call_screen.dart';
import 'screens/home_screens.dart';
import 'screens/setup_screens.dart';
import 'services/app_state.dart';
import 'services/backend.dart';
import 'services/call_service.dart';
import 'services/ring.dart';
import 'services/tones.dart';
import 'services/update_service.dart';
import 'theme.dart';
import 'widgets/update_widgets.dart';

Future<void> main() async {
  WidgetsFlutterBinding.ensureInitialized();
  // Konfigurasi Firebase dibaca dari google-services.json (Android) dan
  // GoogleService-Info.plist (iOS) yang ditambahkan saat build.
  await Firebase.initializeApp(options: firebaseOptions());
  await Backend.signIn();
  await Ring.init();
  final app = await AppState.load();
  runApp(CouzeeApp(app: app));
}

class CouzeeApp extends StatelessWidget {
  const CouzeeApp({super.key, required this.app});

  final AppState app;

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'Couzee',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: Root(app: app),
    );
  }
}

enum _Overlay { none, setup, avatar, parent, shareGuide }

/// Memilih layar dari keadaan aplikasi dan panggilan, tanpa tumpukan
/// navigasi yang bisa membingungkan anak.
class Root extends StatefulWidget {
  const Root({super.key, required this.app});

  final AppState app;

  @override
  State<Root> createState() => _RootState();
}

class _RootState extends State<Root> with WidgetsBindingObserver {
  Backend? _backend;
  CallService? _call;
  PairView? _pair;
  StreamSubscription? _pairSub;
  Timer? _heartbeat;
  _Overlay _overlay = _Overlay.none;
  final _updates = UpdateService();

  AppState get app => widget.app;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    unawaited(_updates.check());
    if (app.isSetUp) {
      _start();
    } else {
      _overlay = _Overlay.setup;
    }
  }

  Future<void> _start() async {
    final backend = Backend(app);
    final call = CallService(backend);
    await call.init();
    call.addListener(_onCall);
    _pairSub = backend.watchPair().listen((p) => setState(() => _pair = p));
    setState(() {
      _backend = backend;
      _call = call;
    });
    unawaited(backend.registerPushToken().catchError((_) {}));
    // Kirim profil (termasuk jenis perangkat) setiap aplikasi dibuka.
    unawaited(backend.publishProfile().catchError((_) {}));
    _goOnline(true);
  }

  Future<void> _stop() async {
    _heartbeat?.cancel();
    await _pairSub?.cancel();
    _call?.removeListener(_onCall);
    _call?.dispose();
    _call = null;
    _backend = null;
  }

  /// Status "siap main" diperbarui tiap menit selama aplikasi terbuka.
  void _goOnline(bool online) {
    _heartbeat?.cancel();
    final b = _backend;
    if (b == null) return;
    unawaited(b.setOnline(online).catchError((_) {}));
    if (online) {
      _heartbeat = Timer.periodic(
        const Duration(seconds: 60),
        (_) => b.setOnline(true).catchError((_) {}),
      );
    }
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // Couzee dibuka saat berdering: dering di aplikasi menggantikan notifikasi.
    if (state == AppLifecycleState.resumed && _call?.phase == CallPhase.ringing) {
      unawaited(Ring.cancel().catchError((_) {}));
      unawaited(Tones.incoming());
    }
    if (state == AppLifecycleState.paused) _call?.markLeftForGame();
    // Saat berbagi layar, aplikasi ada di belakang game tapi tetap "online".
    if (_call?.phase == CallPhase.active) return;
    if (state == AppLifecycleState.resumed) unawaited(_updates.check());
    _goOnline(state == AppLifecycleState.resumed);
  }

  void _onCall() {
    final phase = _call!.phase;
    final foreground = WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (phase != CallPhase.ringing || foreground) {
      unawaited(Ring.cancel().catchError((_) {}));
    }
    // Nada: dering saat ada yang menelepon. Di latar belakang, dering tablet
    // datang dari notifikasi. Nada tunggu dimulai oleh CallService setelah
    // kamera dan mikrofon siap (lihat CallService.call).
    if (phase == CallPhase.ringing) {
      if (foreground) unawaited(Tones.incoming());
    } else if (phase == CallPhase.calling) {
      // biarkan nada tunggu berjalan
    } else {
      unawaited(Tones.stop());
    }
    if (phase == CallPhase.active) {
      WakelockPlus.enable();
    } else {
      WakelockPlus.disable();
    }
    setState(() {});
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    _stop();
    super.dispose();
  }

  Future<void> _openParent() async {
    if (await parentGate(context)) setState(() => _overlay = _Overlay.parent);
  }

  Future<void> _startSharing() async {
    final call = _call!;
    final messenger = ScaffoldMessenger.of(context);
    final ok = await call.startSharing();
    // Izin yang ditutup sudah punya layar "coba lagi" sendiri.
    if (ok || call.shareStep == ShareStep.denied || call.phase != CallPhase.active) return;
    final why = call.shareError;
    messenger.showSnackBar(
      SnackBar(
        duration: const Duration(seconds: 8),
        content: Text('Belum bisa berbagi game. Coba lagi, ya!'
            '${why == null ? '' : '\n($why)'}'),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    switch (_overlay) {
      case _Overlay.setup:
        return SetupScreen(
          app: app,
          onDone: () async {
            await _stop();
            setState(() => _overlay = _Overlay.avatar);
            await _start();
          },
        );
      case _Overlay.avatar:
        return AvatarScreen(app: app, onDone: () => setState(() => _overlay = _Overlay.none));
      case _Overlay.parent:
        return _ParentScreen(
          app: app,
          updates: _updates,
          pair: _pair,
          onBack: () => setState(() => _overlay = _Overlay.none),
          onSetup: () => setState(() => _overlay = _Overlay.setup),
          onAvatar: () => setState(() => _overlay = _Overlay.avatar),
        );
      case _Overlay.shareGuide:
        return ShareGuideScreen(
          onCancel: () => setState(() => _overlay = _Overlay.none),
          onContinue: () {
            setState(() => _overlay = _Overlay.none);
            _startSharing();
          },
        );
      case _Overlay.none:
        break;
    }

    final call = _call;
    final backend = _backend;
    if (call == null || backend == null) {
      return const Scaffold(body: Center(child: CircularProgressIndicator()));
    }
    final cousin = _pair?.cousin ?? const Profile(name: 'Sepupu', avatarId: 'cat');

    switch (call.phase) {
      case CallPhase.ringing:
        return IncomingScreen(caller: cousin, onAccept: call.accept, onDecline: () async {
          await call.decline();
          call.resetToIdle();
        });
      case CallPhase.calling:
        return MessageScreen(
          title: 'Menelepon ${cousin.name}...',
          body: 'Tunggu sebentar, ya',
          profile: cousin,
          secondaryLabel: 'Batal',
          secondaryIsHangUp: true,
          onSecondary: () => call.hangUp(state: 'missed'),
        );
      case CallPhase.notReady:
        return MessageScreen(
          title: '${cousin.name} belum siap',
          body: 'Couzee di iPhone-nya belum dibuka. Coba lagi nanti, ya!',
          profile: cousin,
          sleeping: true,
          primaryLabel: 'Coba lagi',
          onPrimary: () {
            call.resetToIdle();
            call.call(
              cousinOnline: _pair?.cousinOnline ?? false,
              cousinIsIphone: _pair?.cousinIsIphone ?? false,
            );
          },
          secondaryLabel: 'Kembali ke beranda',
          onSecondary: call.resetToIdle,
        );
      case CallPhase.declined:
        return MessageScreen(
          title: '${cousin.name} belum bisa main',
          body: 'Coba lagi nanti, ya!',
          profile: cousin,
          sleeping: true,
          secondaryLabel: 'Kembali ke beranda',
          onSecondary: call.resetToIdle,
        );
      case CallPhase.active:
        return CallScreen(
          call: call,
          me: app.me,
          cousin: cousin,
          // Android: jendela izin langsung muncul, petunjuknya ada di
          // belakangnya (lihat share_screens.dart).
          onShare: Platform.isIOS
              ? () => setState(() => _overlay = _Overlay.shareGuide)
              : _startSharing,
        );
      case CallPhase.ended:
        WidgetsBinding.instance.addPostFrameCallback((_) => call.resetToIdle());
        return const Scaffold(body: SizedBox());
      case CallPhase.idle:
        return HomeScreen(
          app: app,
          updates: _updates,
          pair: _pair,
          onCall: () => call.call(
            cousinOnline: _pair?.cousinOnline ?? false,
            cousinIsIphone: _pair?.cousinIsIphone ?? false,
          ),
          onParent: _openParent,
        );
    }
  }
}

class _ParentScreen extends StatelessWidget {
  const _ParentScreen({
    required this.app,
    required this.updates,
    required this.pair,
    required this.onBack,
    required this.onSetup,
    required this.onAvatar,
  });

  final AppState app;
  final UpdateService updates;
  final PairView? pair;
  final VoidCallback onBack;
  final VoidCallback onSetup;
  final VoidCallback onAvatar;

  @override
  Widget build(BuildContext context) {
    final label = czBody.copyWith(fontSize: 13, color: CzColors.muted);
    Widget card(List<Widget> children) => Container(
      margin: const EdgeInsets.only(bottom: 14),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: children),
    );
    return Scaffold(
      appBar: AppBar(
        leading: IconButton(onPressed: onBack, icon: const Icon(Icons.arrow_back_rounded), tooltip: 'Kembali'),
        title: Text('Menu orang tua', style: czTitle.copyWith(fontSize: 24)),
        backgroundColor: CzColors.ground,
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          card([
            Text('PASANGAN PERANGKAT', style: label),
            const SizedBox(height: 6),
            Text(app.pairCode ?? '-', style: czTitle.copyWith(fontSize: 26, letterSpacing: 3)),
            Text('Perangkat ini: ${app.role == Role.anak ? 'Pemain 1' : 'Pemain 2'} (${Platform.isIOS ? 'iPhone' : 'Android'})',
                style: czBody.copyWith(fontSize: 14, color: CzColors.muted)),
            TextButton(onPressed: onSetup, child: const Text('Ubah pengaturan')),
          ]),
          card([
            Text('PROFIL', style: label),
            const SizedBox(height: 6),
            Text(app.me.name, style: czBody.copyWith(fontSize: 18)),
            TextButton(onPressed: onAvatar, child: const Text('Ganti avatar atau foto')),
          ]),
          card([
            Text('VERSI APLIKASI', style: label),
            const SizedBox(height: 6),
            UpdateInfo(
              updates: updates,
              cousinName: pair?.cousin.name ?? 'sepupu',
              cousinPaired: pair?.paired ?? false,
              cousinBuild: pair?.cousin.build,
            ),
          ]),
          card([
            Text('CATATAN', style: label),
            const SizedBox(height: 6),
            Text(
              Platform.isIOS
                  ? 'Di iPhone, Couzee perlu diperpanjang tiap 7 hari. SideStore melakukannya otomatis saat tersambung Wi-Fi.'
                  : 'Agar tablet selalu berdering, matikan penghemat baterai untuk Couzee dan izinkan mulai otomatis.',
              style: czBody.copyWith(fontSize: 15, fontWeight: FontWeight.w700),
            ),
          ]),
        ],
      ),
    );
  }
}
