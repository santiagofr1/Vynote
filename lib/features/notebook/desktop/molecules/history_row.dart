import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';
import '../../../editor/page_editor/page_editor.dart';
import '../atoms/panel_cell.dart';
import '../atoms/panel_section.dart';

/// Deshacer, rehacer y pegar.
class HistoryRow extends StatelessWidget {
  const HistoryRow({super.key, required this.ed});
  final PageEditorState? ed;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final e = ed;
    return PanelSection(
      line: false,
      child: Row(
        children: [
          Expanded(
            child: PanelCell(
              key: const ValueKey('menu-undo'),
              icon: Symbols.undo,
              tooltip: '${l.toolUndo} (Ctrl+Z)',
              onTap: e != null && e.canUndo ? e.undo : null,
            ),
          ),
          Expanded(
            child: PanelCell(
              key: const ValueKey('menu-redo'),
              icon: Symbols.redo,
              tooltip: '${l.toolRedo} (Ctrl+Y)',
              onTap: e != null && e.canRedo ? e.redo : null,
            ),
          ),
          Expanded(
            child: PanelCell(
              key: const ValueKey('menu-paste'),
              icon: Symbols.content_paste,
              tooltip: '${l.deskPaste} (Ctrl+V)',
              onTap: e?.pasteFromKeyboard,
            ),
          ),
        ],
      ),
    );
  }
}
