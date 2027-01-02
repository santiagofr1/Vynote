import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/glass_style.dart';
import '../../../../l10n/l10n.dart';
import '../atoms/panel_cell.dart';
import '../tabs.dart';

/// Nombre de cada pestaña de la columna (es también el título que va debajo).
String sideTabName(L l, SideTab t) => switch (t) {
  SideTab.pages => l.deskSideAll,
  SideTab.marked => l.deskSideMarked,
  SideTab.toc => l.indexTitle,
  SideTab.search => l.commonSearch,
};

/// Las pestañas de ícono de la columna izquierda.
class SideTabs extends StatelessWidget {
  const SideTabs({super.key, required this.tabs, required this.value, required this.onChanged});
  final List<SideTab> tabs;
  final SideTab value;
  final ValueChanged<SideTab> onChanged;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    return Container(
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: g.divider))),
      child: Row(
        children: [
          for (final t in tabs)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 1),
                child: PanelCell(
                  key: Key(t.keyName),
                  icon: t.icon,
                  tooltip: sideTabName(context.l10n, t),
                  selected: t == value,
                  onTap: () => onChanged(t),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
