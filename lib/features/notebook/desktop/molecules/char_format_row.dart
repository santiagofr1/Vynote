import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';
import '../../../../l10n/l10n.dart';
import '../../../editor/panels/format_bar.dart' show kFormatHighlights;
import '../../../editor/tools/text_blocks.dart';
import '../atoms/color_swatch_dot.dart';
import '../atoms/panel_cell.dart';
import 'format_menu.dart';

/// Negrita, cursiva, subrayado, tachado y resaltado.
class CharFormatRow extends StatelessWidget {
  const CharFormatRow({super.key, required this.fields});
  final TextFields? fields;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ed = fields?.target;
    final h = ed?.currentHighlight;
    Widget fmt(String k, IconData i, String tip, Fmt f) => Expanded(
      child: PanelCell(
        key: ValueKey('ribbon-fmt-$k'),
        icon: i,
        tooltip: tip,
        selected: ed?.fmtActive(f) ?? false,
        onTap: ed == null ? null : () => ed.toggleFmt(f),
      ),
    );
    return Row(
      children: [
        fmt('bold', Symbols.format_bold, l.formatBold, Fmt.bold),
        fmt('italic', Symbols.format_italic, l.formatItalic, Fmt.italic),
        fmt('underline', Symbols.format_underlined, l.formatUnderline, Fmt.underline),
        fmt('strike', Symbols.format_strikethrough, l.formatStrike, Fmt.strike),
        Expanded(
          child: FormatMenu(
            button: (open) => PanelCell(
              key: const ValueKey('ribbon-fmt-hl'),
              icon: Symbols.format_ink_highlighter,
              tooltip: l.formatHighlight,
              selected: h != null,
              onTap: ed == null ? null : open,
            ),
            items: (close) {
              void set(int? v) {
                close();
                ed?.setHighlight(v);
              }

              return [
                SizedBox(
                  width: 150,
                  child: Wrap(
                    spacing: 2,
                    runSpacing: 2,
                    children: [
                      ColorSwatchDot(
                        key: const Key('hl-none'),
                        color: null,
                        selected: h == null,
                        onTap: () => set(null),
                        child: const Icon(Symbols.format_color_reset, size: 14),
                      ),
                      for (final c in kFormatHighlights)
                        ColorSwatchDot(
                          key: Key('hl-${c.toRadixString(16)}'),
                          color: Color(c),
                          selected: h == c,
                          onTap: () => set(c),
                        ),
                    ],
                  ),
                ),
              ];
            },
          ),
        ),
      ],
    );
  }
}
