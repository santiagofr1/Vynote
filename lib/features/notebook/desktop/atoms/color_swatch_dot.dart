import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/glass_style.dart';

/// Círculo de color de los paneles; el elegido lleva un anillo. [color] null = sin color ([child] va adentro).
class ColorSwatchDot extends StatelessWidget {
  const ColorSwatchDot({
    super.key,
    required this.color,
    required this.onTap,
    this.selected = false,
    this.child,
    this.gradient,
    this.tooltip,
  });
  final Color? color;
  final VoidCallback? onTap;
  final bool selected;
  final Widget? child;
  final Gradient? gradient;
  final String? tooltip;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    final dot = InkWell(
      canRequestFocus: false,
      customBorder: const CircleBorder(),
      onTap: onTap,
      child: Container(
        width: 28,
        height: 28,
        padding: const EdgeInsets.all(2),
        decoration: BoxDecoration(
          shape: BoxShape.circle,
          border: Border.all(color: selected ? g.text : Colors.transparent, width: 1.5),
        ),
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: color,
            gradient: gradient,
            border: Border.all(color: g.text.withValues(alpha: .18), width: .8),
          ),
          child: child,
        ),
      ),
    );
    return tooltip == null ? dot : Tooltip(message: tooltip!, child: dot);
  }
}
