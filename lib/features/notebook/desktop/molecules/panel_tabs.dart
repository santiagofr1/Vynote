import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/glass_style.dart';
import '../../../../l10n/l10n.dart';
import '../atoms/panel_cell.dart';
import '../tabs.dart';

/// Las pestañas del panel de herramientas: ícono arriba y nombre abajo.
class PanelTabs extends StatelessWidget {
  const PanelTabs({super.key, required this.value, required this.onChanged});
  final ToolTab value;
  final ValueChanged<ToolTab> onChanged;

  String _name(L l, ToolTab t) => switch (t) {
    ToolTab.insert => l.deskTabInsert,
    ToolTab.text => l.deskToolText,
    ToolTab.draw => l.deskTabDraw,
    ToolTab.view => l.deskTabView,
  };

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 8, 8, 8),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: g.divider))),
      child: Row(
        children: [
          for (final t in ToolTab.values)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1),
                child: PanelCell(
                  key: ValueKey('ribbon-tab-${t.keyName}'),
                  icon: t.icon,
                  label: _name(context.l10n, t),
                  tooltip: _name(context.l10n, t),
                  selected: t == value,
                  height: 46,
                  onTap: () => onChanged(t),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
