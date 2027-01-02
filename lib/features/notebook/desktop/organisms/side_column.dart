import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';
import '../../../../core/theme/glass_style.dart';
import '../../../../l10n/l10n.dart';
import '../../../../shared/ui/atoms/glass_panel.dart';
import '../molecules/side_tabs.dart';
import '../tabs.dart';

/// La columna izquierda: pestañas, título, el contenido de la elegida y "Hoja nueva" fija abajo.
/// En un lienzo infinito solo hay índice y búsqueda.
class DesktopSidePanel extends StatelessWidget {
  const DesktopSidePanel({
    super.key,
    required this.nb,
    required this.tab,
    required this.onTab,
    required this.body,
    required this.width,
    this.onMindMap,
    this.onNewSheet,
  });
  final Notebook nb;
  final SideTab tab;
  final ValueChanged<SideTab> onTab;
  final Widget body;
  final double width;

  /// "Mapa del índice" (null: no hay entradas o no es la pestaña del índice).
  final VoidCallback? onMindMap;
  final VoidCallback? onNewSheet;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    final l = context.l10n;
    final accent = Theme.of(context).colorScheme.primary;
    return GlassPanel(
      key: const Key('desktopSidePanel'),
      width: width,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          SideTabs(tabs: SideTab.of(nb), value: tab, onChanged: onTab),
          SizedBox(
            height: 40,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Text(sideTabName(l, tab), style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: g.text)),
                if (onMindMap != null)
                  Positioned(
                    right: 8,
                    child: IconButton(
                      key: const Key('indexMindMap'),
                      tooltip: l.indexMindMap,
                      onPressed: onMindMap,
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints.tightFor(width: 30, height: 30),
                      icon: Icon(Symbols.account_tree, size: 18, weight: 300, color: accent),
                    ),
                  ),
              ],
            ),
          ),
          Expanded(child: body),
          if (onNewSheet != null)
            InkWell(
              key: const Key('addPage'),
              onTap: onNewSheet,
              child: Container(
                height: 42,
                decoration: BoxDecoration(border: Border(top: BorderSide(color: g.divider))),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    Icon(Symbols.add, size: 18, weight: 300, color: accent),
                    const SizedBox(width: 8),
                    Text(l.menuInsertSheet, style: TextStyle(fontSize: 13, color: accent)),
                  ],
                ),
              ),
            ),
        ],
      ),
    );
  }
}
