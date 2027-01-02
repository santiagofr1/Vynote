import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/glass_style.dart';
import '../atoms/folder_glyph.dart';

/// Ficha apaisada de carpeta de la vista de portadas: el glifo, el nombre y cuántos cuadernos tiene. Con [selected]
/// (o al soltarle algo encima, [dropping]) se marca el borde.
class FolderTile extends StatelessWidget {
  const FolderTile({
    super.key,
    required this.color,
    required this.name,
    required this.detail,
    required this.selected,
    required this.hover,
    this.dropping = false,
  });
  final Color color;
  final String name, detail;
  final bool selected, hover, dropping;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    final primary = Theme.of(context).colorScheme.primary;
    final marked = selected || dropping;
    // el borde marcado es de 2 px: el relleno lo compensa para que el contenido no se mueva
    final extra = marked ? 1.0 : 0.0;
    return Container(
      padding: EdgeInsets.symmetric(horizontal: 14 - extra),
      decoration: BoxDecoration(
        color: g.selected.withValues(alpha: g.selected.a * (hover || marked ? .82 : .55)),
        borderRadius: BorderRadius.circular(kGlassControlRadius),
        border: Border.all(color: marked ? primary : g.edge, width: marked ? 2 : 1),
      ),
      child: Row(
        children: [
          FolderGlyph(color: color),
          const SizedBox(width: 13),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13.5, height: 1.35, color: g.text),
                ),
                Text(
                  detail,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 12.5, height: 1.35, color: g.muted),
                ),
              ],
            ),
          ),
        ],
      ),
    );
  }
}
