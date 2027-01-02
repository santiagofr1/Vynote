import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/glass_style.dart';

/// Anchos de las columnas Hojas y Modificado de la lista.
const kListPagesW = 100.0, kListDateW = 130.0;

/// Una fila de la tabla: ícono o miniatura, nombre (con estrella y candado), hojas y fecha.
class ListRow extends StatelessWidget {
  const ListRow({
    super.key,
    required this.leading,
    required this.name,
    required this.pages,
    required this.date,
    required this.selected,
    required this.hover,
    this.subtitle,
    this.favoriteKey,
    this.locked = false,
    this.dropping = false,
  });
  final Widget leading;
  final String name, pages, date;
  final String? subtitle;
  final Key? favoriteKey;
  final bool selected, hover, locked, dropping;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    final cs = Theme.of(context).colorScheme;
    final muted = TextStyle(fontSize: 13, color: g.muted);
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 8, vertical: 1),
      padding: const EdgeInsets.symmetric(horizontal: 12),
      decoration: BoxDecoration(
        color: dropping
            ? cs.primary.withValues(alpha: .14)
            : selected
            ? g.selected
            : hover
            ? g.track
            : null,
        borderRadius: BorderRadius.circular(kGlassControlRadius),
      ),
      child: Row(
        children: [
          SizedBox(width: 34, child: Center(child: leading)),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Flexible(
                      child: Text(
                        name,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(fontSize: 14, fontWeight: FontWeight.w500, color: g.text),
                      ),
                    ),
                    if (favoriteKey != null) ...[
                      const SizedBox(width: 6),
                      Icon(Symbols.star, key: favoriteKey, size: 15, fill: 1, color: cs.primary),
                    ],
                    if (locked) ...[
                      const SizedBox(width: 6),
                      Icon(Symbols.lock, size: 15, weight: 300, color: g.muted),
                    ],
                  ],
                ),
                if (subtitle != null)
                  Text(subtitle!, maxLines: 1, overflow: TextOverflow.ellipsis, style: muted.copyWith(fontSize: 12)),
              ],
            ),
          ),
          SizedBox(width: kListPagesW, child: Text(pages, maxLines: 1, style: muted)),
          SizedBox(width: kListDateW, child: Text(date, maxLines: 1, style: muted)),
        ],
      ),
    );
  }
}
