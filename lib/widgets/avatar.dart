import 'dart:convert';
import 'dart:math' as math;

import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Avatar bawaan, digambar dengan kode supaya aplikasi tetap ringan
/// (tanpa file gambar). id disimpan di profil.
enum AvatarKind { bear, cat, rabbit, robot, lion, frog }

AvatarKind avatarFromId(String? id) => AvatarKind.values.firstWhere(
  (a) => a.name == id,
  orElse: () => AvatarKind.bear,
);

String avatarLabel(AvatarKind a) => switch (a) {
  AvatarKind.bear => 'Beruang',
  AvatarKind.cat => 'Kucing',
  AvatarKind.rabbit => 'Kelinci',
  AvatarKind.robot => 'Robot',
  AvatarKind.lion => 'Singa',
  AvatarKind.frog => 'Katak',
};

/// Menampilkan foto profil jika ada (base64 JPEG kecil), jika tidak avatar.
class ProfilePicture extends StatelessWidget {
  const ProfilePicture({
    super.key,
    required this.avatarId,
    this.photoBase64,
    this.size = 80,
    this.sleeping = false,
  });

  final String? avatarId;
  final String? photoBase64;
  final double size;
  final bool sleeping;

  @override
  Widget build(BuildContext context) {
    final photo = photoBase64;
    if (photo != null && photo.isNotEmpty) {
      return ClipOval(
        child: Image.memory(
          base64Decode(photo),
          width: size,
          height: size,
          fit: BoxFit.cover,
          gaplessPlayback: true,
        ),
      );
    }
    return SizedBox(
      width: size,
      height: size,
      child: CustomPaint(
        painter: _AvatarPainter(avatarFromId(avatarId), sleeping: sleeping),
      ),
    );
  }
}

class _AvatarPainter extends CustomPainter {
  _AvatarPainter(this.kind, {this.sleeping = false});

  final AvatarKind kind;
  final bool sleeping;

  static const _orange = Color(0xFFF6A04D);
  static const _mint = Color(0xFF5CC9A7);
  static const _pink = Color(0xFFF28CB1);
  static const _robot = Color(0xFF9B7BE0);
  static const _mane = Color(0xFFE8A33D);
  static const _lion = Color(0xFFF7CF5A);
  static const _frog = Color(0xFF8BD36A);

  @override
  void paint(Canvas canvas, Size size) {
    final s = size.width / 100;
    canvas.scale(s);
    final ink = Paint()..color = CzColors.ink;
    final line = Paint()
      ..color = CzColors.ink
      ..style = PaintingStyle.stroke
      ..strokeWidth = 4
      ..strokeCap = StrokeCap.round;
    Paint fill(Color c) => Paint()..color = c;

    void eyes(double y, double dx, [double r = 5]) {
      if (sleeping) {
        for (final x in [50 - dx, 50 + dx]) {
          canvas.drawArc(
            Rect.fromCenter(center: Offset(x, y), width: 12, height: 8),
            0,
            math.pi,
            false,
            line,
          );
        }
        return;
      }
      canvas.drawCircle(Offset(50 - dx, y), r, ink);
      canvas.drawCircle(Offset(50 + dx, y), r, ink);
    }

    void smile(double y, double w) {
      final p = Path()
        ..moveTo(50 - w, y)
        ..quadraticBezierTo(50, y + 10, 50 + w, y);
      canvas.drawPath(p, line);
    }

    switch (kind) {
      case AvatarKind.bear:
        canvas.drawCircle(const Offset(24, 26), 14, fill(_orange));
        canvas.drawCircle(const Offset(76, 26), 14, fill(_orange));
        canvas.drawCircle(const Offset(50, 54), 38, fill(_orange));
        eyes(50, 12);
        smile(66, 12);
      case AvatarKind.cat:
        canvas.drawPath(
          Path()
            ..moveTo(14, 40)
            ..lineTo(22, 6)
            ..lineTo(44, 24)
            ..close(),
          fill(_mint),
        );
        canvas.drawPath(
          Path()
            ..moveTo(86, 40)
            ..lineTo(78, 6)
            ..lineTo(56, 24)
            ..close(),
          fill(_mint),
        );
        canvas.drawCircle(const Offset(50, 56), 38, fill(_mint));
        eyes(52, 13);
        smile(68, 10);
      case AvatarKind.rabbit:
        canvas.drawRRect(
          RRect.fromLTRBR(26, 2, 42, 42, const Radius.circular(8)),
          fill(_pink),
        );
        canvas.drawRRect(
          RRect.fromLTRBR(58, 2, 74, 42, const Radius.circular(8)),
          fill(_pink),
        );
        canvas.drawCircle(const Offset(50, 60), 36, fill(_pink));
        eyes(56, 12);
        smile(72, 8);
      case AvatarKind.robot:
        canvas.drawLine(
          const Offset(50, 6),
          const Offset(50, 22),
          Paint()
            ..color = _robot
            ..strokeWidth = 5,
        );
        canvas.drawCircle(const Offset(50, 6), 6, fill(_robot));
        canvas.drawRRect(
          RRect.fromLTRBR(14, 22, 86, 88, const Radius.circular(18)),
          fill(_robot),
        );
        if (sleeping) {
          eyes(50, 14);
        } else {
          canvas.drawCircle(const Offset(36, 50), 8, fill(Colors.white));
          canvas.drawCircle(const Offset(64, 50), 8, fill(Colors.white));
        }
        canvas.drawRRect(
          RRect.fromLTRBR(34, 68, 66, 74, const Radius.circular(3)),
          ink,
        );
      case AvatarKind.lion:
        canvas.drawCircle(const Offset(50, 52), 46, fill(_mane));
        canvas.drawCircle(const Offset(50, 54), 32, fill(_lion));
        eyes(50, 10, 4.5);
        smile(66, 8);
      case AvatarKind.frog:
        canvas.drawCircle(const Offset(30, 28), 16, fill(_frog));
        canvas.drawCircle(const Offset(70, 28), 16, fill(_frog));
        canvas.drawOval(
          Rect.fromCenter(center: const Offset(50, 60), width: 84, height: 64),
          fill(_frog),
        );
        if (sleeping) {
          eyes(28, 20);
        } else {
          canvas.drawCircle(const Offset(30, 28), 7, ink);
          canvas.drawCircle(const Offset(70, 28), 7, ink);
        }
        smile(66, 18);
    }
  }

  @override
  bool shouldRepaint(covariant _AvatarPainter old) =>
      old.kind != kind || old.sleeping != sleeping;
}
