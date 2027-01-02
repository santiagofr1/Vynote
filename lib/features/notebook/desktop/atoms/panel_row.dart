import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/glass_style.dart';

/// Renglón de una lista de acciones: ícono de color, nombre y, a la derecha, el atajo o una tilde.
class PanelRow extends StatelessWidget {
  const PanelRow({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.shortcut,
    this.checked = false,
    this.fill = false,
    this.divider = true,
  });
  final IconData icon;
  final String label;
  final String? shortcut;
  final VoidCallback? onTap;
  final bool checked, fill, divider;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    final accent = Theme.of(context).colorScheme.primary;
    return Semantics(
      button: true,
      selected: checked,
      child: Opacity(
        opacity: onTap == null ? .38 : 1,
        child: InkWell(
          canRequestFocus: false,
          hoverColor: accent.withValues(alpha: .08),
          onTap: onTap,
          child: Container(
            height: 38,
            padding: const EdgeInsets.symmetric(horizontal: 8),
            decoration: divider ? BoxDecoration(border: Border(bottom: BorderSide(color: g.divider))) : null,
            child: Row(
              children: [
                Icon(icon, size: 18, weight: 300, fill: fill ? 1 : 0, color: accent),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: g.text),
                  ),
                ),
                if (checked) Icon(Symbols.check, size: 16, weight: 400, color: accent),
                if (shortcut != null) ...[
                  const SizedBox(width: 8),
                  Text(shortcut!, style: TextStyle(fontSize: 11, color: g.muted)),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}
