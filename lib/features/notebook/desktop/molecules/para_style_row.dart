import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';
import '../../../../core/theme/glass_style.dart';
import '../../../../l10n/l10n.dart';
import '../../../editor/tools/text_blocks.dart';
import '../atoms/panel_cell.dart';

/// Estilo del párrafo: Título, Subtítulo o Normal.
class ParaStyleRow extends StatelessWidget {
  const ParaStyleRow({super.key, required this.fields});
  final TextFields? fields;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final g = GlassStyle.from(context);
    final ed = fields?.target;
    final cur = ed?.activePara.style;
    return Row(
      key: const ValueKey('ribbon-fmt-style'),
      children: [
        for (final (s, name, weight) in [
          (ParaStyle.title, l.formatTitle, FontWeight.w700),
          (ParaStyle.subtitle, l.formatSubtitle, FontWeight.w600),
          (ParaStyle.normal, l.formatNormal, FontWeight.w400),
        ])
          Expanded(
            child: PanelCell(
              key: ValueKey('ribbon-fmt-style-${s.name}'),
              tooltip: name,
              selected: cur == s,
              onTap: ed == null ? null : () => ed.setParaStyle(s),
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12.5, fontWeight: weight, color: g.text),
              ),
            ),
          ),
      ],
    );
  }
}
