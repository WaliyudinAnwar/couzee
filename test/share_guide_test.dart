import 'package:couzee/screens/share_screens.dart';
import 'package:couzee/theme.dart';
import 'package:couzee/widgets/buttons.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('tulisan tombol izin mengikuti versi dan bahasa Android', () {
    expect(captureStartLabel(sdk: 33, languageCode: 'id'), 'Mulai sekarang');
    expect(captureStartLabel(sdk: 34, languageCode: 'id'), 'Mulai');
    expect(captureStartLabel(sdk: 35, languageCode: 'en'), 'Start');
    expect(captureStartLabel(sdk: 33, languageCode: 'en'), 'Start now');
  });

  Future<void> open(WidgetTester t, Size size, Widget screen) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.localeTestValue = const Locale('id');
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearLocaleTestValue);
    await t.pumpWidget(MaterialApp(theme: buildTheme(), home: screen));
    expect(t.takeException(), isNull);
  }

  for (final size in const [Size(960, 600), Size(600, 960), Size(800, 500)]) {
    testWidgets('satu tombol besar, terlihat tanpa menggulir ($size)', (t) async {
      var taps = 0;
      final screens = {
        'Buka Roblox': OpenGameScreen(cousinName: 'Budi', robloxInstalled: true, onOpen: () => taps++),
        'Buka game': OpenGameScreen(cousinName: 'Budi', robloxInstalled: false, onOpen: () => taps++),
        'Berhenti berbagi': StopSharingScreen(
          cousinName: 'Budi',
          cousinAvatar: 'bear',
          cousinPhoto: null,
          onStop: () => taps++,
          onBackToGame: () {},
        ),
        'Coba lagi': ShareRetryScreen(onRetry: () => taps++, onBack: () {}),
      };
      for (final MapEntry(key: label, value: screen) in screens.entries) {
        await open(t, size, screen);
        expect(find.byType(BigButton), findsOneWidget);
        expect(t.getRect(find.byType(BigButton)).bottom, lessThan(size.height));
        await t.tap(find.text(label));
      }
      expect(taps, screens.length);
    });
  }

  testWidgets('petunjuk izin hanya berisi kalimat, tanpa tombol contoh', (t) async {
    await open(t, const Size(960, 600), const SharePermissionScreen(androidSdk: 35));
    expect(find.text('Sentuh Mulai'), findsOneWidget);
    expect(find.byType(BigButton), findsNothing);
  });
}
