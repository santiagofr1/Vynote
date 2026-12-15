import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../../l10n/l10n.dart';

/// Pestañas de las secciones sobre la hoja (como las de un cuaderno de hojas). Clic cambia de sección; clic derecho o
/// doble clic abre la lista de secciones pegada a esa pestaña (renombrar, mover, borrar); "+" crea una sección.
/// Debajo, una línea de 3 px que las separa de la hoja.
class DesktopSectionTabs extends StatefulWidget {
  const DesktopSectionTabs({
    super.key,
    required this.nb,
    required this.onOpen,
    required this.onList,
    this.onNew,
  });
  final Notebook nb;
  final ValueChanged<String> onOpen;

  /// Lista de secciones anclada a la pestaña (global).
  final ValueChanged<Rect> onList;
  /// Sección nueva (null en modo lectura: no hay botón +).
  final VoidCallback? onNew;

  @override
  State<DesktopSectionTabs> createState() => _DesktopSectionTabsState();
}

class _DesktopSectionTabsState extends State<DesktopSectionTabs> {
  String? _lastId; // para detectar el doble clic sin demorar el clic simple
  DateTime _lastAt = DateTime.fromMillisecondsSinceEpoch(0);

  void _list(BuildContext tabContext) {
    final b = tabContext.findRenderObject() as RenderBox;
    widget.onList(b.localToGlobal(Offset.zero) & b.size);
  }

  void _tap(BuildContext tabContext, Section s) {
    final now = DateTime.now();
    final dbl = _lastId == s.id && now.difference(_lastAt) < const Duration(milliseconds: 350);
    _lastId = s.id;
    _lastAt = now;
    if (dbl) {
      _list(tabContext);
    } else {
      widget.onOpen(s.id);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final nb = widget.nb;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        SizedBox(
          height: 32,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    scrollDirection: Axis.horizontal,
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        for (final s in nb.sections) _tab(cs, s, s.id == nb.activeSection.id),
                      ],
                    ),
                  ),
                ),
                if (widget.onNew != null)
                Tooltip(
                  message: context.l10n.deskNewSection,
                  child: IconButton(
                    key: const Key('newSectionTab'),
                    onPressed: widget.onNew,
                    iconSize: 18,
                    visualDensity: VisualDensity.compact,
                    constraints: const BoxConstraints.tightFor(width: 30, height: 28),
                    padding: EdgeInsets.zero,
                    icon: Icon(Symbols.add, weight: 300, color: cs.onSurfaceVariant),
                  ),
                ),
              ],
            ),
          ),
        ),
        Container(height: 3, color: cs.primary),
      ],
    );
  }

  Widget _tab(ColorScheme cs, Section s, bool active) => Builder(
    builder: (c) => GestureDetector(
      key: ValueKey('sectionTab-${s.id}'),
      onSecondaryTap: () => _list(c),
      child: Padding(
        padding: const EdgeInsets.only(right: 3),
        child: Material(
          color: active ? cs.primary : cs.surfaceContainer,
          shape: RoundedRectangleBorder(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(7)),
            side: active ? BorderSide.none : BorderSide(color: cs.outlineVariant),
          ),
          child: InkWell(
            borderRadius: const BorderRadius.vertical(top: Radius.circular(7)),
            onTap: () => _tap(c, s),
            child: Container(
              height: 28,
              constraints: const BoxConstraints(minWidth: 64, maxWidth: 200),
              padding: const EdgeInsets.symmetric(horizontal: 14),
              alignment: Alignment.center,
              child: Text(
                s.name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontSize: 13,
                  fontWeight: active ? FontWeight.w500 : FontWeight.w400,
                  color: active ? cs.onPrimary : cs.onSurface,
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
