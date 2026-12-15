import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

/// Título de la zona central de la biblioteca de escritorio: las migas de pan "Biblioteca / Carpeta / Subcarpeta" (cada
/// parte con acción se puede tocar) o un título suelto ("Favoritos", "Resultados de «x»"). La última va grande.
class DeskLibTitle extends StatelessWidget {
  const DeskLibTitle({super.key, required this.crumbs});

  /// (texto, acción); la última no lleva acción.
  final List<(String, VoidCallback?)> crumbs;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final parts = <Widget>[];
    for (var i = 0; i < crumbs.length; i++) {
      final (text, onTap) = crumbs[i];
      final last = i == crumbs.length - 1;
      if (i > 0) {
        parts.add(Icon(Symbols.chevron_right, size: 18, weight: 300, color: cs.onSurfaceVariant));
      }
      parts.add(
        Flexible(
          child: InkWell(
            key: Key('deskLibCrumb-$i'),
            borderRadius: BorderRadius.circular(6),
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
              child: Text(
                text,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: last ? 20 : 14,
                  fontWeight: last ? FontWeight.w500 : FontWeight.w400,
                  color: last ? cs.onSurface : cs.onSurfaceVariant,
                ),
              ),
            ),
          ),
        ),
      );
    }
    return Padding(
      key: const Key('deskLibTitle'),
      padding: const EdgeInsets.fromLTRB(14, 14, 20, 6),
      child: Row(crossAxisAlignment: CrossAxisAlignment.center, children: parts),
    );
  }
}
