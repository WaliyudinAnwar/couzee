import 'dart:io';

import 'package:material_ui/material_ui.dart';

import '../services/app_state.dart';
import '../services/backend.dart';
import '../theme.dart';
import '../widgets/avatar.dart';
import '../widgets/buttons.dart';

/// Beranda: foto sepupu, status siap main, satu tombol besar Telepon.
class HomeScreen extends StatelessWidget {
  const HomeScreen({
    super.key,
    required this.app,
    required this.pair,
    required this.onCall,
    required this.onParent,
  });

  final AppState app;
  final PairView? pair;
  final VoidCallback onCall;
  final VoidCallback onParent;

  @override
  Widget build(BuildContext context) {
    final cousin = pair?.cousin;
    final online = pair?.cousinOnline ?? false;
    // Tablet selalu bisa dibunyikan; iPhone hanya saat aplikasinya terbuka.
    final cousinIsIphone = pair?.cousinIsIphone ?? false;
    final status = !cousinIsIphone
        ? 'Siap ditelepon'
        : online
            ? 'Siap main'
            : 'Belum membuka Couzee';
    return Scaffold(
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(32, 24, 32, 24),
          child: Column(
            children: [
              Row(
                children: [
                  GestureDetector(
                    onLongPress: onParent,
                    child: Text('Couzee', style: czTitle.copyWith(fontSize: 32, color: CzColors.primary, fontWeight: FontWeight.w700)),
                  ),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.fromLTRB(6, 6, 12, 6),
                    decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999)),
                    child: Row(
                      children: [
                        ProfilePicture(avatarId: app.me.avatarId, photoBase64: app.me.photo, size: 32),
                        const SizedBox(width: 8),
                        Text(app.me.name, style: czBody.copyWith(fontSize: 15)),
                      ],
                    ),
                  ),
                ],
              ),
              Expanded(
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Container(
                      width: 220,
                      height: 220,
                      padding: const EdgeInsets.all(22),
                      decoration: BoxDecoration(
                        color: CzColors.lilacLight,
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.white, width: 8),
                      ),
                      child: cousin == null
                          ? const SizedBox()
                          : ProfilePicture(avatarId: cousin.avatarId, photoBase64: cousin.photo, size: 160),
                    ),
                    const SizedBox(height: 16),
                    Text(cousin?.name ?? '...', style: czTitle.copyWith(fontSize: 34)),
                    const SizedBox(height: 12),
                    Container(
                      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 8),
                      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(999)),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Container(
                            width: 12,
                            height: 12,
                            decoration: BoxDecoration(
                              shape: BoxShape.circle,
                              color: !cousinIsIphone || online ? CzColors.green : CzColors.lilacMid,
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(status, style: czBody.copyWith(fontSize: 17)),
                        ],
                      ),
                    ),
                  ],
                ),
              ),
              BigButton.call(onPressed: pair?.paired == true ? onCall : null),
              const SizedBox(height: 20),
              Row(
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  const Icon(Icons.lock_outline_rounded, size: 16, color: CzColors.muted),
                  const SizedBox(width: 6),
                  Text(
                    pair?.paired == false ? 'Menunggu perangkat sepupu dipasang' : 'Orang tua: tahan logo 3 detik',
                    style: czBody.copyWith(fontSize: 13, color: CzColors.muted),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Layar berdering (terutama di tablet).
class IncomingScreen extends StatelessWidget {
  const IncomingScreen({super.key, required this.caller, required this.onAccept, required this.onDecline});

  final Profile caller;
  final VoidCallback onAccept;
  final VoidCallback onDecline;

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width > MediaQuery.sizeOf(context).height;
    final pic = Container(
      width: 280,
      height: 280,
      padding: const EdgeInsets.all(40),
      decoration: const BoxDecoration(
        color: CzColors.lilacLight,
        shape: BoxShape.circle,
        boxShadow: [
          BoxShadow(color: Color(0xFFEFE6FF), spreadRadius: 20),
          BoxShadow(color: Color(0xFFF3ECFF), spreadRadius: 40),
        ],
      ),
      child: ProfilePicture(avatarId: caller.avatarId, photoBase64: caller.photo, size: 200),
    );
    final actions = SizedBox(
      width: 380,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text('${caller.name} menelepon!', style: czTitle.copyWith(fontSize: 44, height: 1.1)),
          const SizedBox(height: 28),
          BigButton.call(onPressed: onAccept, label: 'Terima'),
          const SizedBox(height: 20),
          BigButton(
            label: 'Nanti saja',
            icon: Icons.close_rounded,
            color: CzColors.red,
            shadow: CzColors.redDark,
            onPressed: onDecline,
            height: 72,
            fontSize: 26,
          ),
        ],
      ),
    );
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            child: Flex(
              direction: wide ? Axis.horizontal : Axis.vertical,
              mainAxisSize: MainAxisSize.min,
              children: [pic, SizedBox(width: wide ? 96 : 0, height: wide ? 0 : 72), actions],
            ),
          ),
        ),
      ),
    );
  }
}

/// Layar sederhana: menunggu, belum siap, atau ditolak.
class MessageScreen extends StatelessWidget {
  const MessageScreen({
    super.key,
    required this.title,
    required this.body,
    required this.profile,
    this.sleeping = false,
    this.primaryLabel,
    this.onPrimary,
    required this.secondaryLabel,
    required this.onSecondary,
    this.secondaryIsHangUp = false,
  });

  final String title;
  final String body;
  final Profile profile;
  final bool sleeping;
  final String? primaryLabel;
  final VoidCallback? onPrimary;
  final String secondaryLabel;
  final VoidCallback onSecondary;
  final bool secondaryIsHangUp;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(32),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(
                    child: Container(
                      width: 220,
                      height: 220,
                      padding: const EdgeInsets.all(30),
                      decoration: const BoxDecoration(color: CzColors.lilacLight, shape: BoxShape.circle),
                      child: ProfilePicture(
                        avatarId: profile.avatarId,
                        photoBase64: sleeping ? null : profile.photo,
                        size: 160,
                        sleeping: sleeping,
                      ),
                    ),
                  ),
                  const SizedBox(height: 28),
                  Text(title, textAlign: TextAlign.center, style: czTitle.copyWith(fontSize: 38, height: 1.1)),
                  const SizedBox(height: 10),
                  Text(body, textAlign: TextAlign.center, style: czBody.copyWith(fontSize: 19, color: CzColors.muted)),
                  const SizedBox(height: 28),
                  if (primaryLabel != null) ...[
                    BigButton.primary(label: primaryLabel!, onPressed: onPrimary, icon: Icons.refresh_rounded),
                    const SizedBox(height: 12),
                  ],
                  if (secondaryIsHangUp)
                    BigButton(
                      label: secondaryLabel,
                      icon: Icons.close_rounded,
                      color: CzColors.red,
                      shadow: CzColors.redDark,
                      onPressed: onSecondary,
                      height: 72,
                      fontSize: 26,
                    )
                  else
                    TextButton(
                      onPressed: onSecondary,
                      style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
                      child: Text(secondaryLabel, style: czBody.copyWith(fontSize: 18, color: CzColors.muted)),
                    ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tulisan yang tampil di jendela izin rekam layar milik Android. Panduannya
/// selalu berbahasa Indonesia, tetapi tulisan tombol di jendela itu mengikuti
/// bahasa dan versi Android, jadi contohnya disamakan supaya anak mengenalinya.
({String start, String cancel, String entire, String title}) captureDialogTexts({
  required int? sdk,
  required String languageCode,
}) {
  final old = sdk != null && sdk < 34; // Android 13 ke bawah
  return languageCode == 'en'
      ? (
          start: old ? 'Start now' : 'Start',
          cancel: 'Cancel',
          entire: 'Entire screen',
          title: 'Start recording or casting with Couzee?',
        )
      : (
          start: old ? 'Mulai sekarang' : 'Mulai',
          cancel: 'Batal',
          entire: 'Seluruh layar',
          title: 'Mulai merekam atau mentransmisikan dengan Couzee?',
        );
}

/// Panduan sebelum jendela izin sistem muncul, dengan contoh gambar tombol
/// yang harus disentuh.
class ShareGuideScreen extends StatelessWidget {
  const ShareGuideScreen({
    super.key,
    required this.onContinue,
    required this.onCancel,
    this.androidSdk,
    this.retry = false,
  });

  final VoidCallback onContinue;
  final VoidCallback onCancel;
  final int? androidSdk;

  /// true jika izinnya baru saja ditutup tanpa menekan tombol mulai.
  final bool retry;

  Widget _step(int n, String t) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      children: [
        CircleAvatar(
          radius: 20,
          backgroundColor: CzColors.primary,
          child: Text('$n', style: czTitle.copyWith(color: Colors.white, fontSize: 20)),
        ),
        const SizedBox(width: 14),
        Expanded(child: Text(t, style: czBody.copyWith(fontSize: 18))),
      ],
    ),
  );

  Widget _target(String text) => Container(
    height: 56,
    alignment: Alignment.center,
    padding: const EdgeInsets.symmetric(horizontal: 12),
    decoration: BoxDecoration(
      color: CzColors.lilacLight,
      borderRadius: BorderRadius.circular(16),
      border: Border.all(color: CzColors.primary, width: 4),
    ),
    child: Text(text, style: czBody.copyWith(fontSize: 18, color: CzColors.primaryDark)),
  );

  Widget _exampleCard(List<Widget> children) => Container(
    padding: const EdgeInsets.all(20),
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(28),
      border: Border.all(color: CzColors.lilacMid, width: 2),
    ),
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ...children,
        const SizedBox(height: 10),
        Text(
          'Contoh. Tampilan asli bisa sedikit berbeda.',
          textAlign: TextAlign.center,
          style: czBody.copyWith(fontSize: 13, color: CzColors.muted),
        ),
      ],
    ),
  );

  @override
  Widget build(BuildContext context) {
    final texts = captureDialogTexts(
      sdk: androidSdk,
      languageCode: View.of(context).platformDispatcher.locale.languageCode,
    );
    // Pilihan satu aplikasi/seluruh layar baru ada sejak Android 14.
    final hasChoice = androidSdk == null || androidSdk! >= 34;

    final Widget example;
    final List<Widget> steps;
    if (Platform.isIOS) {
      example = _exampleCard([_target('Mulai Siaran')]);
      steps = [
        _step(1, 'Sentuh Mulai Siaran'),
        _step(2, 'Tunggu 3, 2, 1'),
        _step(3, 'Buka game kamu'),
      ];
    } else {
      example = _exampleCard([
        Text(texts.title, style: czBody.copyWith(fontSize: 16)),
        const SizedBox(height: 14),
        if (hasChoice) ...[
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            decoration: BoxDecoration(
              color: CzColors.ground,
              borderRadius: BorderRadius.circular(14),
            ),
            child: Row(
              children: [
                const Icon(Icons.check_circle_rounded, color: CzColors.green),
                const SizedBox(width: 10),
                Expanded(child: Text(texts.entire, style: czBody.copyWith(fontSize: 16))),
              ],
            ),
          ),
          const SizedBox(height: 14),
        ],
        Row(
          children: [
            Expanded(
              child: Text(
                texts.cancel,
                textAlign: TextAlign.center,
                style: czBody.copyWith(fontSize: 16, color: CzColors.muted),
              ),
            ),
            // Anak mungkin langsung menyentuh contohnya: anggap sebagai lanjut.
            Expanded(
              flex: 2,
              child: GestureDetector(onTap: onContinue, child: _target(texts.start)),
            ),
          ],
        ),
        const Row(
          children: [
            Spacer(),
            Expanded(
              flex: 2,
              child: Icon(Icons.touch_app_rounded, size: 44, color: CzColors.primary),
            ),
          ],
        ),
      ]);
      steps = [
        _step(1, 'Sentuh Oke, lanjut'),
        _step(2, 'Sentuh ${texts.start}'),
        _step(3, 'Buka game kamu'),
        if (hasChoice)
          Text(
            'Kalau ditanya, pilih ${texts.entire}.',
            style: czBody.copyWith(fontSize: 15, color: CzColors.muted),
          ),
      ];
    }

    final heading = [
      Text(
        retry ? 'Belum jadi. Coba lagi, yuk!' : 'Ayo bagikan game!',
        textAlign: TextAlign.center,
        style: czTitle.copyWith(fontSize: 30),
      ),
      const SizedBox(height: 6),
      Text(
        retry ? 'Nanti sentuh tombol ${texts.start}, ya' : 'Sebentar lagi muncul layar izin',
        textAlign: TextAlign.center,
        style: czBody.copyWith(fontSize: 17, color: CzColors.muted),
      ),
      const SizedBox(height: 20),
    ];
    final buttons = [
      const SizedBox(height: 16),
      BigButton.primary(label: 'Oke, lanjut', onPressed: onContinue),
      const SizedBox(height: 6),
      TextButton(
        onPressed: onCancel,
        style: TextButton.styleFrom(minimumSize: const Size.fromHeight(48)),
        child: Text('Tidak jadi', style: czBody.copyWith(fontSize: 17, color: CzColors.muted)),
      ),
    ];

    return Scaffold(
      body: SafeArea(
        child: LayoutBuilder(
          builder: (context, c) {
            // Tablet mendatar: dua kolom, supaya tombolnya langsung terlihat
            // tanpa menggulir.
            final wide = c.maxWidth >= 720 && c.maxWidth > c.maxHeight;
            return Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: BoxConstraints(maxWidth: wide ? 860 : 420),
                  child: wide
                      ? Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ...heading,
                            Row(
                              children: [
                                Expanded(child: example),
                                const SizedBox(width: 32),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.stretch,
                                    children: [...steps, ...buttons],
                                  ),
                                ),
                              ],
                            ),
                          ],
                        )
                      : Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            ...heading,
                            example,
                            const SizedBox(height: 20),
                            ...steps,
                            ...buttons,
                          ],
                        ),
                ),
              ),
            );
          },
        ),
      ),
    );
  }
}
