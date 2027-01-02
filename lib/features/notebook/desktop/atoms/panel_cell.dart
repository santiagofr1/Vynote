import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/glass_style.dart';
import '../../../../core/theme/metrics.dart';

/// Casilla plana de los paneles: ícono (o [child]) con un texto opcional debajo. No toma el foco, así el bloque de texto
/// sigue escribiendo. Sin [onTap] queda atenuada.
class PanelCell extends StatelessWidget {
  const PanelCell({
    super.key,
    this.icon,
    this.child,
    this.label,
    required this.tooltip,
    required this.onTap,
    this.selected = false,
    this.fill = false,
    this.height = 34,
  });
  final IconData? icon;
  final Widget? child;
  final String? label;
  final String tooltip;
  final VoidCallback? onTap;
  final bool selected, fill;
  final double height;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    final accent = Theme.of(context).colorScheme.primary;
    final radius = BorderRadius.circular(kGlassControlRadius);
    return Tooltip(
      message: tooltip,
      waitDuration: kTooltipWait,
      child: Semantics(
        button: true,
        selected: selected,
        child: Opacity(
          opacity: onTap == null ? .38 : 1,
          child: Material(
            color: selected ? accent.withValues(alpha: .13) : Colors.transparent,
            borderRadius: radius,
            child: InkWell(
              canRequestFocus: false,
              borderRadius: radius,
              hoverColor: accent.withValues(alpha: .08),
              onTap: onTap,
              child: SizedBox(
                height: height,
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    child ?? Icon(icon, size: 18, weight: 300, fill: fill ? 1 : 0, color: accent),
                    if (label != null) ...[
                      const SizedBox(height: 4),
                      Text(
                        label!,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 11, color: g.text, fontWeight: selected ? FontWeight.w500 : null),
                      ),
                    ],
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
