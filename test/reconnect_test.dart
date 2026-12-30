import 'package:couzee/services/app_state.dart';
import 'package:couzee/services/call_service.dart';
import 'package:flutter_test/flutter_test.dart';

import 'build12/call_service.dart' as build12;
import 'support/fake_world.dart';

const tablet = Role.sepupu;
const phone = Role.anak;

void main() {
  late World world;
  late FakeBackend tabletNet, phoneNet;
  late CallService t;

  /// Perangkat sepupu: versi baru ([CallService]) atau build 12.
  late dynamic p;
  late WidgetTester tester;

  Future<void> wait(int seconds) async {
    for (var i = 0; i < seconds * 2; i++) {
      await tester.pump(const Duration(milliseconds: 500));
      // Beberapa Future dari pustaka Dart hidup di luar waktu tiruan.
      await tester.runAsync(() => Future<void>.delayed(Duration.zero));
    }
  }

  String phaseOf(dynamic call) => (call.phase as Enum).name;

  /// Seperti main.dart: layar "selesai" langsung kembali ke beranda.
  void homeAfterEnd(dynamic call) => call.addListener(() {
    if (phaseOf(call) == 'ended') Future.microtask(() => call.resetToIdle());
  });

  Future<void> start(WidgetTester w, {required bool phoneIsOld}) async {
    tester = w;
    world = World(w.binding.defaultBinaryMessenger);
    tabletNet = world.client(tablet);
    phoneNet = world.client(phone);
    t = CallService(tabletNet);
    p = phoneIsOld ? build12.CallService(phoneNet) : CallService(phoneNet);
    await t.init();
    await p.init();
    homeAfterEnd(t);
    homeAfterEnd(p);
  }

  Future<void> connect({required bool tabletCalls}) async {
    final dynamic from = tabletCalls ? t : p, to = tabletCalls ? p : t;
    from.call(cousinOnline: true, cousinIsIphone: false);
    await wait(1);
    expect(phaseOf(to), 'ringing');
    to.accept();
    await wait(1);
    expect(phaseOf(t), 'active');
    expect(phaseOf(p), 'active');
    expect(world.livePc(tablet)!.state, 'connected');
    expect(world.livePc(phone)!.state, 'connected');
  }

  void expectConnected() {
    expect(phaseOf(t), 'active');
    expect(phaseOf(p), 'active');
    expect(t.reconnecting, isFalse);
    expect(world.livePc(tablet)!.state, 'connected');
    expect(world.livePc(phone)!.state, 'connected');
    expect(world.log, isEmpty);
  }

  Future<void> finish() async {
    t.hangUp();
    await wait(1);
    expect(phaseOf(t), 'idle');
    if (phaseOf(p) != 'idle') {
      p.hangUp();
      await wait(1);
    }
    expect(phaseOf(p), 'idle');
    expect(world.openCameras, 0);
    expect(world.openScreens, 0);
    world.dispose();
  }

  for (final tabletCalls in [true, false]) {
    final who = tabletCalls ? 'tablet menelepon' : 'sepupu menelepon';

    group('keduanya versi baru, $who:', () {
      testWidgets('Wi-Fi tablet putus 40 detik, tersambung tanpa menelepon ulang', (w) async {
        await start(w, phoneIsOld: false);
        await connect(tabletCalls: tabletCalls);
        final pc = world.livePc(tablet)!.id;
        await t.startSharing();
        await wait(1);
        tabletNet.goOffline();
        world.dropLink();
        await wait(40);
        expect(t.reconnecting, isTrue);
        expect(phaseOf(p), 'active');
        world.restoreLink();
        tabletNet.goOnline();
        await wait(25);
        expectConnected();
        expect(world.livePc(tablet)!.id, pc);
        expect(t.iAmSharing, isTrue);
        expect(p.cousinSharing, isTrue);
        await finish();
      });

      testWidgets('dua kali putus berturut-turut', (w) async {
        await start(w, phoneIsOld: false);
        await connect(tabletCalls: tabletCalls);
        for (var i = 0; i < 2; i++) {
          phoneNet.goOffline();
          world.dropLink();
          await wait(30);
          world.restoreLink();
          phoneNet.goOnline();
          await wait(25);
          expectConnected();
        }
        await finish();
      });

      testWidgets('menutup saat terputus: sepupu ikut selesai, tidak ditelepon ulang', (w) async {
        await start(w, phoneIsOld: false);
        await connect(tabletCalls: tabletCalls);
        tabletNet.goOffline();
        world.dropLink();
        await wait(15);
        t.hangUp();
        await wait(1);
        expect(phaseOf(t), 'idle');
        expect(p.reconnecting, isTrue);
        tabletNet.goOnline();
        await wait(1);
        expect(phaseOf(p), 'idle');
        await wait(30);
        expect(phaseOf(t), 'idle');
        await finish();
      });

      testWidgets('tidak pernah pulih: menyerah setelah 2 menit', (w) async {
        await start(w, phoneIsOld: false);
        await connect(tabletCalls: tabletCalls);
        world.dropLink();
        await wait(100);
        expect(t.reconnecting, isTrue);
        await wait(40);
        expect(phaseOf(t), 'idle');
        expect(phaseOf(p), 'idle');
        await finish();
      });
    });

    group('sepupu masih build 12, $who:', () {
      testWidgets('panggilan biasa, berbagi layar, dan menutup tetap jalan', (w) async {
        await start(w, phoneIsOld: true);
        await connect(tabletCalls: tabletCalls);
        await t.startSharing();
        await wait(1);
        expect(p.cousinSharing, isTrue);
        await p.startSharing();
        await wait(1);
        expect(t.cousinSharing, isTrue);
        expect(t.iAmSharing, isFalse);
        p.hangUp();
        await wait(1);
        expect(phaseOf(t), 'idle');
        await wait(30);
        expect(phaseOf(p), 'idle'); // tidak ditelepon ulang
        await finish();
      });

      testWidgets('putus sebentar pulih lewat jalur lama', (w) async {
        await start(w, phoneIsOld: true);
        await connect(tabletCalls: tabletCalls);
        world.dropLink();
        await wait(12);
        expect(t.reconnecting, isTrue);
        world.healOldPath();
        await wait(1);
        expectConnected();
        await finish();
      });

      for (final tabletLost in [true, false]) {
        testWidgets('Wi-Fi ${tabletLost ? 'tablet' : 'sepupu'} putus lama: '
            'tablet menelepon ulang sendiri, siaran game berlanjut', (w) async {
          await start(w, phoneIsOld: true);
          await connect(tabletCalls: tabletCalls);
          await t.startSharing();
          await wait(1);
          final net = tabletLost ? tabletNet : phoneNet;
          net.goOffline();
          world.dropLink();
          await wait(40);
          expect(phaseOf(p), 'idle');
          expect(phaseOf(t), 'active');
          expect(t.reconnecting, isTrue);
          world.restoreLink();
          net.goOnline();
          await wait(2);
          expect(phaseOf(p), 'ringing');
          expect(t.reconnecting, isTrue);
          p.accept();
          await wait(2);
          expectConnected();
          expect(t.iAmSharing, isTrue);
          expect(p.cousinSharing, isTrue);
          expect(world.openScreens, 1);
          expect(world.livePc(tablet)!.sending['2'], startsWith('screen'));
          await finish();
        });
      }

      testWidgets('telepon ulang tidak dijawab: selesai, tidak menelepon terus', (w) async {
        await start(w, phoneIsOld: true);
        await connect(tabletCalls: tabletCalls);
        world.dropLink();
        await wait(25);
        world.restoreLink();
        expect(phaseOf(p), 'ringing');
        await wait(45);
        expect(phaseOf(t), 'idle');
        expect(phaseOf(p), 'idle');
        await finish();
      });

      testWidgets('telepon ulang ditolak: selesai', (w) async {
        await start(w, phoneIsOld: true);
        await connect(tabletCalls: tabletCalls);
        world.dropLink();
        await wait(25);
        expect(phaseOf(p), 'ringing');
        await p.decline();
        p.resetToIdle();
        await wait(1);
        expect(phaseOf(t), 'declined');
        t.resetToIdle();
        await finish();
      });

      testWidgets('sepupu menelepon lagi lebih dulu: tablet langsung tersambung', (w) async {
        await start(w, phoneIsOld: true);
        await connect(tabletCalls: tabletCalls);
        tabletNet.goOffline();
        world.dropLink();
        await wait(40);
        expect(phaseOf(p), 'idle');
        p.call(cousinOnline: true, cousinIsIphone: false);
        await wait(3);
        world.restoreLink();
        tabletNet.goOnline();
        await wait(2);
        expectConnected();
        await finish();
      });
    });
  }
}
