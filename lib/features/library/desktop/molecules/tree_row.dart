import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/glass_style.dart';

/// Una fila del panel lateral: ícono, nombre, cantidad y, en las carpetas, la flechita para desplegar.
class TreeRow extends StatelessWidget {
  const TreeRow({
    super.key,
    required this.leading,
    required this.label,
    required this.selected,
    required this.onTap,
    this.count = 0,
    this.open = false,
    this.dropping = false,
    this.muted = false,
    this.height = 36,
    this.onToggle,
    this.toggleKey,
    this.toggleTooltip,
  });
  final Widget leading;
  final String label;
  final bool selected, open, dropping, muted;
  final int count;
  final double height;

  /// Null: la fila la maneja quien la envuelve (los cuadernos del árbol).
  final VoidCallback? onTap;
  final VoidCallback? onToggle;
  final Key? toggleKey;
  final String? toggleTooltip;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    final radius = BorderRadius.circular(kGlassControlRadius);
    final row = Container(
      height: height,
      padding: EdgeInsets.only(left: 10, right: onToggle == null ? 10 : 4),
      child: Row(
        children: [
          leading,
          const SizedBox(width: 11),
          Expanded(
            child: Text(
              label,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(
                fontSize: height < 36 ? 12.5 : 13,
                fontWeight: selected ? FontWeight.w500 : FontWeight.w400,
                color: muted ? g.muted : g.text,
              ),
            ),
          ),
          if (count > 0) Text('$count', style: TextStyle(fontSize: 12, color: g.muted)),
          if (onToggle != null)
            Padding(
              padding: const EdgeInsets.only(left: 4),
              child: Tooltip(
                message: toggleTooltip ?? '',
                child: InkWell(
                  key: toggleKey,
                  borderRadius: radius,
                  onTap: onToggle,
                  child: SizedBox.square(
                    dimension: 24,
                    child: Icon(open ? Symbols.expand_more : Symbols.chevron_right, size: 17, weight: 300, color: g.muted),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
    return Material(
      color: dropping
          ? Theme.of(context).colorScheme.primary.withValues(alpha: .18)
          : selected
          ? g.text.withValues(alpha: .09)
          : Colors.transparent,
      borderRadius: radius,
      child: onTap == null ? row : InkWell(borderRadius: radius, onTap: onTap, child: row),
    );
  }
}
