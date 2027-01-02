import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/glass_style.dart';
import '../../../../core/theme/metrics.dart';

/// Campo desplegable plano (línea abajo y flechita).
class DropBox extends StatelessWidget {
  const DropBox({super.key, required this.text, required this.tooltip, required this.onTap, this.style});
  final String text, tooltip;
  final TextStyle? style;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    return Tooltip(
      message: tooltip,
      waitDuration: kTooltipWait,
      child: Opacity(
        opacity: onTap == null ? .38 : 1,
        child: InkWell(
          canRequestFocus: false,
          onTap: onTap,
          child: Container(
            height: 34,
            padding: const EdgeInsets.only(left: 6),
            decoration: BoxDecoration(border: Border(bottom: BorderSide(color: g.divider))),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    text,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, color: g.text).merge(style),
                  ),
                ),
                Icon(Symbols.arrow_drop_down, size: 20, weight: 300, color: g.muted),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
