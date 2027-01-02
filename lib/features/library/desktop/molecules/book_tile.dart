import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/glass_style.dart';
import '../atoms/book_cover.dart';

/// Tarjeta de un cuaderno en la vista de portadas: tapa, nombre y detalle.
class BookTile extends StatelessWidget {
  const BookTile({
    super.key,
    required this.color,
    required this.page,
    required this.name,
    required this.detail,
    required this.selected,
    required this.hover,
    required this.locked,
    this.favoriteKey,
  });
  final Color color;
  final Widget? page;
  final String name, detail;
  final bool selected, hover, locked;

  /// Key de la estrella; null si no es favorito.
  final Key? favoriteKey;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    final primary = Theme.of(context).colorScheme.primary;
    return Container(
      padding: const EdgeInsets.fromLTRB(8, 10, 8, 6),
      decoration: BoxDecoration(
        color: selected ? g.selected.withValues(alpha: g.selected.a * .6) : null,
        borderRadius: BorderRadius.circular(kGlassControlRadius),
        border: Border.all(color: selected ? primary : Colors.transparent, width: 2),
      ),
      child: Column(
        children: [
          SizedBox(
            width: 150,
            height: 212,
            child: Stack(
              clipBehavior: Clip.none,
              children: [
                Positioned.fill(
                  child: BookCover(color: color, page: page, open: hover, locked: locked),
                ),
                if (favoriteKey != null)
                  Positioned(
                    top: 6,
                    right: 6,
                    child: Container(
                      padding: const EdgeInsets.all(3),
                      decoration: BoxDecoration(color: g.solid, shape: BoxShape.circle),
                      child: Icon(Symbols.star, key: favoriteKey, size: 15, fill: 1, color: primary),
                    ),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Text(
            name,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontWeight: FontWeight.w600, fontSize: 13, color: g.text),
          ),
          const SizedBox(height: 2),
          Text(
            detail,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(fontSize: 12.5, color: g.muted),
          ),
        ],
      ),
    );
  }
}
