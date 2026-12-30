import 'package:material_ui/material_ui.dart';

import '../theme.dart';
import '../widgets/avatar.dart';
import '../widgets/buttons.dart';

// Layar-layar berbagi game di Android. Aturannya: satu layar, satu tujuan,
// jadi setiap layar hanya punya satu tombol besar.

/// Tulisan tombol mulai di jendela izin rekam layar milik Android. Tulisannya
/// mengikuti versi dan bahasa tablet, jadi petunjuk Couzee disamakan supaya
/// anak mengenalinya.
String captureStartLabel({required int? sdk, required String languageCode}) {
  final old = sdk != null && sdk < 34; // Android 13 ke bawah
  if (languageCode == 'en') return old ? 'Start now' : 'Start';
  return old ? 'Mulai sekarang' : 'Mulai';
}

/// Tampil di belakang jendela izin Android. Tujuan: sentuh tombol mulai.
class SharePermissionScreen extends StatelessWidget {
  const SharePermissionScreen({super.key, required this.androidSdk, this.starting = false});

  final int? androidSdk;

  /// Izin sudah diberikan dan siaran sedang disiapkan.
  final bool starting;

  @override
  Widget build(BuildContext context) {
    final label = captureStartLabel(
      sdk: androidSdk,
      languageCode: View.of(context).platformDispatcher.locale.languageCode,
    );
    return Scaffold(
      backgroundColor: CzColors.ink,
      body: SafeArea(
        child: starting
            ? const Center(child: CircularProgressIndicator(color: CzColors.lilacLight))
            // Di bagian atas, karena jendela izin menutupi bagian tengah.
            : Align(
                alignment: Alignment.topCenter,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
                  child: FittedBox(
                    child: Column(
                      children: [
                        Text('Sentuh $label', style: czTitle.copyWith(fontSize: 48, color: Colors.white)),
                        const Icon(Icons.arrow_downward_rounded, size: 48, color: CzColors.lilacLight),
                      ],
                    ),
                  ),
                ),
              ),
      ),
    );
  }
}

/// Siaran baru mulai. Tujuan: buka game.
class OpenGameScreen extends StatelessWidget {
  const OpenGameScreen({
    super.key,
    required this.cousinName,
    required this.robloxInstalled,
    required this.onOpen,
  });

  final String cousinName;
  final bool robloxInstalled;
  final VoidCallback onOpen;

  @override
  Widget build(BuildContext context) => _OneGoalScreen(
    picture: const Icon(Icons.sports_esports_rounded, size: 120, color: CzColors.primary),
    title: 'Sekarang buka game-mu',
    subtitle: '$cousinName sudah bisa melihat layarmu',
    button: robloxInstalled ? 'Buka Roblox' : 'Buka game',
    onPressed: onOpen,
  );
}

/// Anak kembali ke Couzee setelah main. Tujuan: berhenti berbagi.
class StopSharingScreen extends StatelessWidget {
  const StopSharingScreen({
    super.key,
    required this.cousinName,
    required this.cousinAvatar,
    required this.cousinPhoto,
    required this.onStop,
    required this.onBackToGame,
  });

  final String cousinName;
  final String cousinAvatar;
  final String? cousinPhoto;
  final VoidCallback onStop;
  final VoidCallback onBackToGame;

  @override
  Widget build(BuildContext context) => _OneGoalScreen(
    picture: ProfilePicture(avatarId: cousinAvatar, photoBase64: cousinPhoto, size: 96),
    title: 'Sudah selesai main?',
    subtitle: '$cousinName masih bisa melihat layarmu',
    button: 'Berhenti berbagi',
    onPressed: onStop,
    backLabel: 'Kembali ke game',
    onBack: onBackToGame,
  );
}

/// Jendela izin tertutup tanpa menyentuh mulai. Tujuan: coba lagi.
class ShareRetryScreen extends StatelessWidget {
  const ShareRetryScreen({super.key, required this.onRetry, required this.onBack});

  final VoidCallback onRetry;
  final VoidCallback onBack;

  @override
  Widget build(BuildContext context) => _OneGoalScreen(
    picture: const Icon(Icons.refresh_rounded, size: 120, color: CzColors.primary),
    title: 'Yuk, coba lagi!',
    subtitle: 'Layarmu belum terlihat',
    button: 'Coba lagi',
    onPressed: onRetry,
    backLabel: 'Kembali ke panggilan',
    onBack: onBack,
  );
}

/// Kerangka bersama: gambar tablet, satu kalimat, satu tombol besar.
class _OneGoalScreen extends StatelessWidget {
  const _OneGoalScreen({
    required this.picture,
    required this.title,
    required this.subtitle,
    required this.button,
    required this.onPressed,
    this.backLabel,
    this.onBack,
  });

  final Widget picture;
  final String title;
  final String subtitle;
  final String button;
  final VoidCallback onPressed;
  final String? backLabel;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Stack(
          children: [
            Center(
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 480),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Center(
                        child: ExcludeSemantics(
                          child: Container(
                            width: 300,
                            height: 190,
                            alignment: Alignment.center,
                            decoration: BoxDecoration(
                              color: CzColors.lilacLight,
                              borderRadius: BorderRadius.circular(26),
                              border: Border.all(color: CzColors.ink, width: 15),
                            ),
                            child: picture,
                          ),
                        ),
                      ),
                      const SizedBox(height: 24),
                      FittedBox(
                        fit: BoxFit.scaleDown,
                        child: Text(title, style: czTitle.copyWith(fontSize: 44)),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        subtitle,
                        textAlign: TextAlign.center,
                        style: czBody.copyWith(fontSize: 20, color: CzColors.muted),
                      ),
                      const SizedBox(height: 24),
                      BigButton.primary(label: button, onPressed: onPressed, height: 100),
                      const SizedBox(height: 6),
                    ],
                  ),
                ),
              ),
            ),
            if (onBack != null)
              Positioned(
                left: 24,
                top: 20,
                child: IconButton.filled(
                  onPressed: onBack,
                  tooltip: backLabel,
                  iconSize: 34,
                  style: IconButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: CzColors.muted,
                    fixedSize: const Size.square(64),
                  ),
                  icon: const Icon(Icons.chevron_left_rounded),
                ),
              ),
          ],
        ),
      ),
    );
  }
}
