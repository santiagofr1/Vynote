import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';
import '../../../../l10n/l10n.dart';
import '../../../editor/tools/text_blocks.dart';
import '../atoms/panel_cell.dart';

/// Alineación, listas y sangría del párrafo.
class ParagraphGrid extends StatelessWidget {
  const ParagraphGrid({super.key, required this.fields});
  final TextFields? fields;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ed = fields?.target;
    final p = ed?.activePara;
    Widget cell(String k, IconData i, String tip, bool on, VoidCallback? onTap) => Expanded(
      child: PanelCell(key: ValueKey('ribbon-fmt-$k'), icon: i, tooltip: tip, selected: on, onTap: onTap),
    );
    Widget al(String k, IconData i, String tip, ParaAlign a) =>
        cell(k, i, tip, p?.align == a, ed == null ? null : () => ed.setAlign(a));
    Widget list(String k, IconData i, String tip, ListKind kind) =>
        cell(k, i, tip, p?.list == kind, ed == null ? null : () => ed.setList(kind));
    return Column(
      children: [
        Row(
          children: [
            al('left', Symbols.format_align_left, l.formatAlignLeft, ParaAlign.left),
            al('center', Symbols.format_align_center, l.formatCenter, ParaAlign.center),
            al('right', Symbols.format_align_right, l.formatAlignRight, ParaAlign.right),
            al('justify', Symbols.format_align_justify, l.formatJustify, ParaAlign.justify),
            const Expanded(child: SizedBox.shrink()),
          ],
        ),
        Row(
          children: [
            list('bullet', Symbols.format_list_bulleted, l.formatBullets, ListKind.bullet),
            list('numbered', Symbols.format_list_numbered, l.formatNumbered, ListKind.numbered),
            list('check', Symbols.checklist, l.formatTodo, ListKind.checklist),
            cell('outdent', Symbols.format_indent_decrease, l.formatOutdent, false, ed == null ? null : () => ed.indentBy(-1)),
            cell('indent', Symbols.format_indent_increase, l.formatIndent, false, ed == null ? null : () => ed.indentBy(1)),
          ],
        ),
      ],
    );
  }
}
