import 'package:couzee/screens/home_screens.dart';
import 'package:couzee/theme.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  test('tulisan tombol izin mengikuti versi dan bahasa Android', () {
    expect(captureDialogTexts(sdk: 33, languageCode: 'id').start, 'Mulai sekarang');
    expect(captureDialogTexts(sdk: 34, languageCode: 'id').start, 'Mulai');
    expect(captureDialogTexts(sdk: 35, languageCode: 'en').start, 'Start');
    expect(captureDialogTexts(sdk: 33, languageCode: 'en').start, 'Start now');
  });

  Future<void> open(WidgetTester t, Size size, {int sdk = 35, String lang = 'id', bool retry = false}) async {
    t.view.physicalSize = size;
    t.view.devicePixelRatio = 1;
    t.platformDispatcher.localeTestValue = Locale(lang);
    addTearDown(t.view.reset);
    addTearDown(t.platformDispatcher.clearLocaleTestValue);
    await t.pumpWidget(MaterialApp(
      theme: buildTheme(),
      home: ShareGuideScreen(androidSdk: sdk, retry: retry, onContinue: () {}, onCancel: () {}),
    ));
    expect(t.takeException(), isNull);
  }

  testWidgets('tablet mendatar: tombol lanjut terlihat tanpa menggulir', (t) async {
    await open(t, const Size(960, 600));
    expect(t.getRect(find.text('Oke, lanjut')).bottom, lessThan(600));
    expect(t.getRect(find.text('Tidak jadi')).bottom, lessThan(600));
    expect(find.text('Seluruh layar'), findsOneWidget);
  });

  testWidgets('Android 13 tidak menampilkan pilihan layar', (t) async {
    await open(t, const Size(600, 960), sdk: 33);
    expect(find.text('Mulai sekarang'), findsOneWidget);
    expect(find.text('Seluruh layar'), findsNothing);
  });

  testWidgets('tablet berbahasa Inggris: panduan tetap Indonesia', (t) async {
    await open(t, const Size(960, 600), lang: 'en', retry: true);
    expect(find.text('Belum jadi. Coba lagi, yuk!'), findsOneWidget);
    expect(find.text('Sentuh Start'), findsOneWidget);
  });
}
