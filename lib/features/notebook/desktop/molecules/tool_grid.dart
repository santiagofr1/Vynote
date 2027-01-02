import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';
import '../../../../l10n/l10n.dart';
import '../../../editor/page_editor/page_editor.dart';
import '../atoms/panel_cell.dart';

/// Grilla de herramientas (tres por fila).
class ToolGrid extends StatelessWidget {
  const ToolGrid({super.key, required this.ed, required this.tools});
  final PageEditorState? ed;
  final List<Tool> tools;

  (IconData, String, String?) _info(L l, Tool t) => switch (t) {
    Tool.select => (Symbols.highlight_alt, l.deskToolSelect, 'S'),
    Tool.pen => (Symbols.stylus, l.deskToolPen, 'P'),
    Tool.hl => (Symbols.ink_highlighter, l.deskToolHighlighter, 'H'),
    Tool.eraser => (Symbols.ink_eraser, l.deskToolEraser, 'E'),
    Tool.text => (Symbols.keyboard, l.deskToolText, 'T'),
    Tool.title => (Symbols.format_list_numbered, l.deskToolTitle, null),
    Tool.paint => (Symbols.brush, l.deskToolPaint, null),
    Tool.shape => (Symbols.shapes, l.deskToolShapes, 'F'),
    Tool.laser => (Symbols.stylus_laser_pointer, l.deskToolLaser, 'L'),
  };

  Widget _cell(BuildContext context, Tool t) {
    final (icon, name, key) = _info(context.l10n, t);
    final e = ed;
    final cell = PanelCell(
      key: ValueKey('ribbon-${t.name}'),
      icon: icon,
      label: name,
      tooltip: key == null ? name : '$name ($key)',
      selected: e?.tools.tool == t,
      height: 52,
      onTap: e == null ? null : () => e.tapTool(t),
    );
    // Título se aplica solo al texto elegido: tocarlo no tiene que sacarle el foco al campo
    return t == Tool.title ? TextFieldTapRegion(child: cell) : cell;
  }

  @override
  Widget build(BuildContext context) => Column(
    children: [
      for (var i = 0; i < tools.length; i += 3)
        Row(
          children: [
            for (var j = i; j < i + 3; j++)
              Expanded(child: j < tools.length ? _cell(context, tools[j]) : const SizedBox.shrink()),
          ],
        ),
    ],
  );
}
