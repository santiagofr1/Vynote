import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';
import '../../../editor/panels/format_bar.dart' show kFormatTextColors;
import '../../../editor/tools/text_blocks.dart';
import '../atoms/color_swatch_dot.dart';

/// Color del texto: automático o uno de la paleta.
class TextColors extends StatelessWidget {
  const TextColors({super.key, required this.fields});
  final TextFields? fields;

  @override
  Widget build(BuildContext context) {
    final ed = fields?.target;
    final cur = ed?.currentColor;
    return TextFieldTapRegion(
      key: const ValueKey('ribbon-fmt-color'),
      child: Opacity(
        opacity: ed == null ? .38 : 1,
        child: Wrap(
          spacing: 2,
          runSpacing: 4,
          children: [
            ColorSwatchDot(
              key: const Key('color-auto'),
              color: null,
              tooltip: context.l10n.formatSizeAuto,
              selected: ed != null && cur == null,
              onTap: ed == null ? null : () => ed.setColor(null),
              child: const Icon(Symbols.format_color_reset, size: 14),
            ),
            for (final c in kFormatTextColors)
              ColorSwatchDot(
                key: Key('color-${c.toRadixString(16)}'),
                color: Color(c),
                selected: cur == c,
                onTap: ed == null ? null : () => ed.setColor(c),
              ),
          ],
        ),
      ),
    );
  }
}
