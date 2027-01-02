import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';
import '../../../../l10n/l10n.dart';
import '../../../editor/page_editor/page_editor.dart';
import '../atoms/panel_row.dart';
import '../atoms/panel_section.dart';
import '../molecules/favorite_colors.dart';
import '../molecules/history_row.dart';
import '../molecules/tool_grid.dart';
import '../molecules/width_control.dart';

/// Pestaña Dibujar: herramientas, colores, grosor y el panel completo de la herramienta (puntas, opacidad, formas,
/// pintura, rueda de color).
class DrawTab extends StatelessWidget {
  const DrawTab({super.key, required this.ed});
  final PageEditorState? ed;

  static const _tools = [Tool.select, Tool.pen, Tool.hl, Tool.eraser, Tool.shape, Tool.paint, Tool.laser];

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final e = ed;
    final tool = e?.tools.tool;
    final sizable = tool == Tool.pen || tool == Tool.hl || tool == Tool.paint || tool == Tool.eraser;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HistoryRow(ed: e),
        PanelSection(title: l.deskHeadTool, child: ToolGrid(ed: e, tools: _tools)),
        PanelSection(
          title: l.penColor,
          child: FavoriteColors(ed: e, onChanged: () => e?.toolsChanged()),
        ),
        if (e != null && tool != Tool.laser)
          PanelSection(
            title: tool == Tool.eraser ? l.deskHeadSize : l.penWidth,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                if (sizable) WidthControl(ts: e.tools, onChanged: e.toolsChanged),
                PanelRow(
                  key: const ValueKey('penWidth'),
                  icon: Symbols.tune,
                  label: switch (tool) {
                    Tool.eraser => l.penPanelEraser,
                    Tool.shape => l.shapesTitle,
                    Tool.paint => l.paintPanelTitle,
                    _ => l.toolPenOptions,
                  },
                  divider: false,
                  onTap: e.openToolPanel,
                ),
              ],
            ),
          ),
      ],
    );
  }
}
