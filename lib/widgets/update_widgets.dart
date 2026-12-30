import 'package:material_ui/material_ui.dart';

import '../services/update_service.dart';
import '../theme.dart';

/// Pesan kecil di beranda. Tidak menutupi tombol Telepon; diketuk untuk
/// masuk ke menu orang tua.
class UpdateBanner extends StatelessWidget {
  const UpdateBanner({super.key, required this.updates, required this.onTap});

  final UpdateService updates;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListenableBuilder(
      listenable: updates,
      builder: (context, _) {
        if (!updates.available) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.only(top: 12),
          child: Material(
            color: CzColors.lilacLight,
            borderRadius: BorderRadius.circular(20),
            child: InkWell(
              borderRadius: BorderRadius.circular(20),
              onTap: onTap,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(Icons.system_update_rounded, size: 22, color: CzColors.primary),
                    const SizedBox(width: 10),
                    Flexible(
                      child: Text(
                        'Ada Couzee versi baru. Panggil orang tua, ya!',
                        style: czBody.copyWith(fontSize: 15),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        );
      },
    );
  }
}

/// Isi kartu "Versi aplikasi" di menu orang tua.
class UpdateInfo extends StatelessWidget {
  const UpdateInfo({
    super.key,
    required this.updates,
    required this.cousinName,
    required this.cousinPaired,
    required this.cousinBuild,
  });

  final UpdateService updates;
  final String cousinName;
  final bool cousinPaired;

  /// Null jika perangkat sepupu memakai versi sebelum fitur ini ada.
  final int? cousinBuild;

  String _status(int build) {
    final latest = updates.latest;
    if (latest == null) return 'build $build';
    return build < latest ? 'build $build, belum terbaru' : 'build $build, sudah terbaru';
  }

  @override
  Widget build(BuildContext context) {
    final line = czBody.copyWith(fontSize: 15, fontWeight: FontWeight.w700);
    return ListenableBuilder(
      listenable: updates,
      builder: (context, _) => Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Perangkat ini: ${updates.current > 0 ? _status(updates.current) : 'build uji coba'}',
            style: line,
          ),
          if (cousinPaired) ...[
            const SizedBox(height: 4),
            Text(
              'Perangkat $cousinName: '
              '${cousinBuild == null ? 'versi lama' : _status(cousinBuild!)}',
              style: line,
            ),
          ],
          if (updates.available) ...[
            const SizedBox(height: 12),
            FilledButton.icon(
              onPressed: () async {
                final messenger = ScaffoldMessenger.of(context);
                if (!await updates.download()) {
                  messenger.showSnackBar(
                    const SnackBar(content: Text('Browser tidak bisa dibuka. Buka halaman Releases secara manual.')),
                  );
                }
              },
              icon: const Icon(Icons.download_rounded),
              label: Text('Unduh build ${updates.latest}'),
            ),
            const SizedBox(height: 8),
            Text(
              'Setelah terunduh, buka file Couzee.apk lalu pilih Perbarui. '
              'Pengaturan tidak hilang, dan versi ini tetap bisa dipakai menelepon.',
              style: line.copyWith(fontSize: 14, color: CzColors.muted),
            ),
          ],
        ],
      ),
    );
  }
}
