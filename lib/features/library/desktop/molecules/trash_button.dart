import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/glass_style.dart';

/// La Papelera al pie del panel lateral: sin fondo, con cuántos cuadernos tiene.
class TrashButton extends StatelessWidget {
  const TrashButton({super.key, required this.label, required this.detail, required this.onTap});
  final String label, detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    return InkWell(
      borderRadius: BorderRadius.circular(kGlassControlRadius),
      onTap: onTap,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(10, 8, 10, 8),
        child: Row(
          children: [
            Icon(Symbols.delete, size: 21, weight: 300, color: g.text),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w500, color: g.text)),
                  Text(detail, style: TextStyle(fontSize: 11, color: g.muted)),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
