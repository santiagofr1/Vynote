import 'package:material_ui/material_ui.dart';

import '../../../core/theme/glass_style.dart';

/// Botón con borde, ícono y texto (sin relleno fuerte de color).
class GlassPillButton extends StatelessWidget {
  const GlassPillButton({super.key, required this.icon, required this.label, required this.onPressed});

  final IconData icon;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    return OutlinedButton.icon(
      onPressed: onPressed,
      icon: Icon(icon, size: 17, weight: 300),
      label: Text(label),
      style: OutlinedButton.styleFrom(
        foregroundColor: g.text,
        side: BorderSide(color: g.text.withValues(alpha: .14)),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kGlassControlRadius)),
        minimumSize: const Size(0, 36),
        padding: const EdgeInsets.fromLTRB(11, 0, 14, 0),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
      ),
    );
  }
}
