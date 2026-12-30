import 'package:material_ui/material_ui.dart';

import '../theme.dart';

/// Tombol besar ramah anak dengan bayangan "tebal" di bawahnya.
class BigButton extends StatelessWidget {
  const BigButton({
    super.key,
    required this.label,
    required this.color,
    required this.shadow,
    required this.onPressed,
    this.icon,
    this.height = 96,
    this.fontSize = 32,
  });

  final String label;
  final IconData? icon;
  final Color color;
  final Color shadow;
  final VoidCallback? onPressed;
  final double height;
  final double fontSize;

  factory BigButton.call({required VoidCallback? onPressed, String label = 'Telepon'}) =>
      BigButton(
        label: label,
        icon: Icons.call_rounded,
        color: CzColors.green,
        shadow: CzColors.greenDark,
        onPressed: onPressed,
        height: 112,
        fontSize: 34,
      );

  factory BigButton.primary({
    required String label,
    required VoidCallback? onPressed,
    IconData? icon,
    double height = 88,
  }) =>
      BigButton(
        label: label,
        icon: icon,
        color: CzColors.primary,
        shadow: CzColors.primaryDark,
        onPressed: onPressed,
        height: height,
        fontSize: 30,
      );

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Container(
        height: height,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(32),
          boxShadow: [BoxShadow(color: shadow, offset: const Offset(0, 6))],
        ),
        child: Material(
          color: onPressed == null ? color.withValues(alpha: .5) : color,
          borderRadius: BorderRadius.circular(32),
          child: InkWell(
            borderRadius: BorderRadius.circular(32),
            onTap: onPressed,
            child: Center(
              // Mengecil jika huruf tablet diatur besar.
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    if (icon != null) ...[
                      Icon(icon, color: Colors.white, size: fontSize + 8),
                      const SizedBox(width: 14),
                    ],
                    Text(
                      label,
                      style: czTitle.copyWith(color: Colors.white, fontSize: fontSize),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Tombol bulat (ikon) untuk layar panggilan, dengan label kecil di bawah.
class RoundAction extends StatelessWidget {
  const RoundAction({
    super.key,
    required this.icon,
    required this.label,
    required this.background,
    required this.foreground,
    required this.onPressed,
    this.size = 64,
    this.showLabel = true,
    this.labelColor = CzColors.lilacLight,
  });

  final IconData icon;
  final String label;
  final Color background;
  final Color foreground;
  final VoidCallback? onPressed;
  final double size;
  final bool showLabel;
  final Color labelColor;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      button: true,
      label: label,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Material(
            color: background,
            shape: const CircleBorder(),
            child: InkWell(
              customBorder: const CircleBorder(),
              onTap: onPressed,
              child: SizedBox(
                width: size,
                height: size,
                child: Icon(icon, color: foreground, size: size * .48),
              ),
            ),
          ),
          if (showLabel) ...[
            const SizedBox(height: 4),
            Text(label, style: czBody.copyWith(color: labelColor, fontSize: 12)),
          ],
        ],
      ),
    );
  }
}
