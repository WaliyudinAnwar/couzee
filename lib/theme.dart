import 'package:material_ui/material_ui.dart';

/// Palet lilac Couzee. Warna bermakna tetap di semua layar:
/// hijau = telepon/terima, ungu = bagikan game, merah = tutup.
class CzColors {
  static const ground = Color(0xFFF6F1FF);
  static const lilacLight = Color(0xFFE9DDFF);
  static const lilacMid = Color(0xFFC4A8F5);
  static const primary = Color(0xFF6D3FD0);
  static const primaryDark = Color(0xFF4C2A99);
  static const ink = Color(0xFF2A1B45);
  static const muted = Color(0xFF5E4F7A);
  static const night = Color(0xFF1E1433);
  static const green = Color(0xFF15803D);
  static const greenDark = Color(0xFF0E5A2B);
  static const red = Color(0xFFC62828);
  static const redDark = Color(0xFF8E1C1C);
  static const live = Color(0xFFF06292);
}

ThemeData buildTheme() {
  final base = ThemeData(
    useMaterial3: true,
    colorScheme: ColorScheme.fromSeed(
      seedColor: CzColors.primary,
      primary: CzColors.primary,
      surface: CzColors.ground,
    ),
    scaffoldBackgroundColor: CzColors.ground,
    fontFamily: 'Nunito',
  );
  return base.copyWith(
    textTheme: base.textTheme.apply(
      bodyColor: CzColors.ink,
      displayColor: CzColors.ink,
    ),
  );
}

const TextStyle czTitle = TextStyle(
  fontFamily: 'Fredoka',
  fontWeight: FontWeight.w600,
  color: CzColors.ink,
);

const TextStyle czBody = TextStyle(
  fontFamily: 'Nunito',
  fontWeight: FontWeight.w800,
  color: CzColors.ink,
);
