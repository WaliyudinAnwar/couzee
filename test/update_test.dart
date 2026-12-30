import 'dart:io';

import 'package:couzee/services/app_state.dart';
import 'package:couzee/services/update_service.dart';
import 'package:couzee/widgets/update_widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

Map<String, Object> rel(String tag, {String asset = 'Couzee.apk', bool draft = false}) => {
  'tag_name': tag,
  'draft': draft,
  'prerelease': false,
  'assets': [
    {'name': asset},
  ],
};

class FakeUpdates extends UpdateService {
  FakeUpdates(int current, this._fake) : super(current: current);
  final int? _fake;
  @override
  int? get latest => _fake;
  @override
  bool get available => (_fake ?? 0) > current;
}

Future<void> show(WidgetTester t, Widget w) =>
    t.pumpWidget(MaterialApp(home: Scaffold(body: Column(children: [w]))));

void main() {
  test('memilih nomor build terbesar yang punya APK', () {
    expect(
      latestApkBuild([
        rel('build-9'),
        rel('build-12'),
        rel('build-13', asset: 'Couzee.ipa'),
        rel('build-14', draft: true),
        rel('v99'),
      ]),
      12,
    );
    expect(latestApkBuild({'message': 'rate limit'}), null);
    expect(latestApkBuild([]), null);
  });

  test('profil versi lama tanpa nomor build tetap terbaca', () {
    expect(Profile.fromMap({'name': 'A', 'avatar': 'cat'}, 'x').build, null);
    expect(Profile.fromMap({'name': 'A', 'build': 12}, 'x').build, 12);
    expect(const Profile(name: 'A', avatarId: 'cat', device: 'android').toMap().containsKey('build'), false);
  });

  testWidgets('pesan hanya muncul jika ada versi baru', (t) async {
    await show(t, UpdateBanner(updates: FakeUpdates(12, 12), onTap: () {}));
    expect(find.textContaining('versi baru'), findsNothing);
    await show(t, UpdateBanner(updates: FakeUpdates(12, null), onTap: () {}));
    expect(find.textContaining('versi baru'), findsNothing);
    await show(t, UpdateBanner(updates: FakeUpdates(12, 13), onTap: () {}));
    expect(find.textContaining('versi baru'), findsOneWidget);
  });

  testWidgets('menu orang tua menunjukkan perangkat yang belum terbaru', (t) async {
    Widget info(int mine, int? theirs) => UpdateInfo(
      updates: FakeUpdates(mine, 13),
      cousinName: 'Sepupu',
      cousinPaired: true,
      cousinBuild: theirs,
    );
    await show(t, info(12, 13));
    expect(find.text('Perangkat ini: build 12, belum terbaru'), findsOneWidget);
    expect(find.text('Perangkat Sepupu: build 13, sudah terbaru'), findsOneWidget);
    expect(find.text('Unduh build 13'), findsOneWidget);
    await show(t, info(13, null));
    expect(find.text('Perangkat Sepupu: versi lama'), findsOneWidget);
    expect(find.textContaining('Unduh'), findsNothing);
  });

  test('di luar Android pemeriksaan tidak berjalan', () async {
    final u = UpdateService(current: 1);
    await u.check();
    expect(u.latest, null);
  }, skip: Platform.isAndroid);
}
