import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/glass_style.dart';

/// Grupo de un panel: línea fina arriba, título chico (opcional) y el contenido.
class PanelSection extends StatelessWidget {
  const PanelSection({super.key, this.title, required this.child, this.line = true});
  final String? title;
  final Widget child;
  final bool line;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    return Container(
      decoration: line ? BoxDecoration(border: Border(top: BorderSide(color: g.divider))) : null,
      padding: const EdgeInsets.fromLTRB(12, 10, 12, 10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          if (title != null)
            Padding(
              padding: const EdgeInsets.only(left: 2, bottom: 6),
              child: Text(title!, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w500, color: g.muted)),
            ),
          child,
        ],
      ),
    );
  }
}
