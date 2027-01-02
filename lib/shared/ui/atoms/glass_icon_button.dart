import 'package:material_ui/material_ui.dart';

import '../../../core/theme/glass_style.dart';

/// Botón cuadrado de 36 px con un ícono fino; [selected] lo deja marcado.
class GlassIconButton extends StatelessWidget {
  const GlassIconButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.selected = false,
  });

  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool selected;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    return IconButton(
      tooltip: tooltip,
      onPressed: onPressed,
      isSelected: selected,
      icon: Icon(icon, size: 18, weight: 300),
      style: IconButton.styleFrom(
        foregroundColor: g.text,
        backgroundColor: selected ? g.selected : Colors.transparent,
        fixedSize: const Size.square(36),
        minimumSize: const Size.square(36),
        padding: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(kGlassControlRadius)),
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
      ),
    );
  }
}
