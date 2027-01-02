import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';
import '../../../../core/theme/glass_style.dart';

/// Renglón del índice: flechita para desplegar (si tiene subtítulos), el título y la hoja. Clic va al título; clic
/// derecho o mantener apretado abre su menú.
class IndexRow extends StatelessWidget {
  const IndexRow({
    super.key,
    required this.entry,
    required this.onOpen,
    this.onMenu,
    this.current = false,
    this.open,
    this.onToggle,
    this.toggleKey,
  });
  final OutlineEntry entry;
  final VoidCallback onOpen;
  final ValueChanged<Offset>? onMenu;

  /// Es el título que se está leyendo.
  final bool current;

  /// null: no tiene nada adentro.
  final bool? open;
  final VoidCallback? onToggle;
  final Key? toggleKey;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    final accent = Theme.of(context).colorScheme.primary;
    final level = entry.level, menu = onMenu;
    return Container(
      decoration: BoxDecoration(
        color: current ? accent.withValues(alpha: .1) : null,
        border: Border(bottom: BorderSide(color: g.divider)),
      ),
      padding: EdgeInsets.only(left: 6 + 12.0 * (level - 1).clamp(0, 5)),
      child: Row(
        children: [
          SizedBox(
            width: 22,
            height: 36,
            child: open == null
                ? null
                : InkWell(
                    key: toggleKey,
                    canRequestFocus: false,
                    onTap: onToggle,
                    child: Icon(open! ? Symbols.expand_more : Symbols.chevron_right, size: 16, weight: 300, color: g.muted),
                  ),
          ),
          Expanded(
            child: Semantics(
              selected: current,
              child: GestureDetector(
                behavior: HitTestBehavior.opaque,
                onSecondaryTapUp: menu == null ? null : (d) => menu(d.globalPosition),
                onLongPressStart: menu == null ? null : (d) => menu(d.globalPosition),
                child: InkWell(
                  canRequestFocus: false,
                  onTap: onOpen,
                  child: ConstrainedBox(
                    constraints: const BoxConstraints(minHeight: 36),
                    child: Padding(
                      padding: const EdgeInsets.only(right: 12),
                      child: Row(
                        children: [
                          Expanded(
                            child: Text(
                              entry.title,
                              maxLines: 2,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                fontSize: level > 2 ? 12 : 13,
                                height: 1.3,
                                fontWeight: level == 1 ? FontWeight.w500 : FontWeight.w400,
                                color: current ? accent : (level > 2 ? g.muted : g.text),
                              ),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text('${entry.sheet + 1}', style: TextStyle(fontSize: 11.5, color: g.muted)),
                        ],
                      ),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
