import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/glass_style.dart';

/// Título de la zona central: las migas "Biblioteca / Carpeta" (o un título suelto) y, a la derecha, cuántos cuadernos
/// y carpetas se ven.
class LibraryTitle extends StatelessWidget {
  const LibraryTitle({super.key, required this.crumbs, required this.summary});

  /// (texto, acción); la última no lleva acción.
  final List<(String, VoidCallback?)> crumbs;
  final String summary;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    return Padding(
      key: const Key('deskLibTitle'),
      padding: const EdgeInsets.fromLTRB(8, 12, 16, 6),
      child: Row(
        children: [
          Expanded(
            child: Row(
              children: [
                for (var i = 0; i < crumbs.length; i++) ...[
            if (i > 0) Icon(Symbols.chevron_right, size: 18, weight: 300, color: g.muted),
            Flexible(
              child: InkWell(
                key: Key('deskLibCrumb-$i'),
                borderRadius: BorderRadius.circular(kGlassControlRadius),
                onTap: crumbs[i].$2,
                child: Padding(
                  padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
                  child: Text(
                    crumbs[i].$1,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      fontSize: i == crumbs.length - 1 ? 18 : 14,
                      fontWeight: i == crumbs.length - 1 ? FontWeight.w700 : FontWeight.w400,
                      color: i == crumbs.length - 1 ? g.text : g.muted,
                    ),
                  ),
                ),
              ),
            ),
          ],
              ],
            ),
          ),
          Text(summary, key: const Key('deskLibStatusBar'), style: TextStyle(fontSize: 12, color: g.muted)),
        ],
      ),
    );
  }
}
