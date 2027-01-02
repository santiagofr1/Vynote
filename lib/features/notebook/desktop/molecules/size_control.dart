import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';
import '../../../../l10n/l10n.dart';
import '../../../editor/tools/rich_editing/rich_editing.dart';
import '../../../editor/tools/text_blocks.dart';
import '../atoms/drop_box.dart';
import '../atoms/menu_option.dart';
import '../atoms/panel_cell.dart';
import 'format_menu.dart';

/// Tamaño de letra: achicar, la lista (o automático) y agrandar.
class SizeControl extends StatelessWidget {
  const SizeControl({super.key, required this.fields});
  final TextFields? fields;

  static String _pt(double pt) => pt == pt.roundToDouble() ? '${pt.round()}' : pt.toStringAsFixed(1);

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ed = fields?.target;
    final auto = ed == null ? 0.0 : autoPt(ed.line), cur = ed?.currentSize;
    final label = ed == null ? '' : (cur != null ? _pt(cur) : (ed.mixedSize ? '' : _pt(auto)));
    return Row(
      children: [
        SizedBox(
          width: 40,
          child: PanelCell(
            key: const ValueKey('ribbon-fmt-size-down'),
            icon: Symbols.text_decrease,
            tooltip: l.formatSizeDown,
            onTap: ed == null ? null : () => ed.stepSize(-1, auto),
          ),
        ),
        Expanded(
          child: FormatMenu(
            button: (open) => DropBox(
              key: const ValueKey('ribbon-fmt-size'),
              text: label,
              tooltip: l.formatSizeAuto,
              style: cur == null ? const TextStyle(fontStyle: FontStyle.italic) : null,
              onTap: ed == null ? null : open,
            ),
            items: (close) => [
              MenuOption(
                key: const Key('fmt-size-auto'),
                label: l.formatSizeAuto,
                selected: cur == null,
                onTap: () {
                  close();
                  ed?.setSize(null);
                },
              ),
              for (final n in kSizes)
                MenuOption(
                  key: Key('fmt-size-${_pt(n)}'),
                  label: _pt(n),
                  selected: cur == n,
                  onTap: () {
                    close();
                    ed?.setSize(n);
                  },
                ),
            ],
          ),
        ),
        SizedBox(
          width: 40,
          child: PanelCell(
            key: const ValueKey('ribbon-fmt-size-up'),
            icon: Symbols.text_increase,
            tooltip: l.formatSizeUp,
            onTap: ed == null ? null : () => ed.stepSize(1, auto),
          ),
        ),
      ],
    );
  }
}
