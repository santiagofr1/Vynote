import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';
import '../../../../l10n/l10n.dart';
import '../../../editor/page_editor/page_editor.dart';
import '../atoms/panel_cell.dart';
import '../atoms/panel_row.dart';
import '../atoms/panel_section.dart';
import '../molecules/char_format_row.dart';
import '../molecules/font_menu.dart';
import '../molecules/history_row.dart';
import '../molecules/para_style_row.dart';
import '../molecules/paragraph_grid.dart';
import '../molecules/size_control.dart';
import '../molecules/text_colors.dart';
import '../molecules/tool_grid.dart';

/// Pestaña Texto: las herramientas de escribir y todo el formato del bloque con foco (sin foco queda atenuado).
class TextTab extends StatelessWidget {
  const TextTab({super.key, required this.ed, required this.spellOn, required this.onSpellCheck});
  final PageEditorState? ed;
  final bool spellOn;
  final ValueChanged<bool> onSpellCheck;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final fields = ed?.textFields;
    final block = fields?.target;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        HistoryRow(ed: ed),
        PanelSection(title: l.deskHeadTool, child: ToolGrid(ed: ed, tools: const [Tool.text, Tool.title])),
        // los botones de formato no le sacan el foco al bloque
        TextFieldTapRegion(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (block != null && block.across != null)
                PanelSection(
                  title: l.deskHeadSelection,
                  child: Row(
                    children: [
                      for (final (k, icon, name, run) in [
                        ('across-copy', Symbols.content_copy, l.commonCopy, block.copyAcross),
                        ('across-cut', Symbols.content_cut, l.formatCut, block.cutAcross),
                        ('across-delete', Symbols.delete, l.commonDelete, block.deleteAcross),
                      ])
                        Expanded(
                          child: PanelCell(
                            key: ValueKey(k),
                            icon: icon,
                            label: name,
                            tooltip: name,
                            height: 50,
                            onTap: run,
                          ),
                        ),
                    ],
                  ),
                ),
              PanelSection(title: l.deskHeadStyle, child: ParaStyleRow(fields: fields)),
              PanelSection(
                title: l.deskHeadFont,
                child: Column(
                  children: [
                    FontMenu(fields: fields),
                    const SizedBox(height: 6),
                    SizeControl(fields: fields),
                    const SizedBox(height: 6),
                    CharFormatRow(fields: fields),
                  ],
                ),
              ),
              PanelSection(title: l.deskHeadParagraph, child: ParagraphGrid(fields: fields)),
              PanelSection(title: l.penColor, child: TextColors(fields: fields)),
            ],
          ),
        ),
        PanelSection(
          child: PanelRow(
            key: const ValueKey('deskSpellCheck'),
            icon: Symbols.spellcheck,
            label: l.settingsSpellCheck,
            checked: spellOn,
            divider: false,
            onTap: () => onSpellCheck(!spellOn),
          ),
        ),
      ],
    );
  }
}
