import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';
import '../../../../core/theme/glass_style.dart';
import '../../../../l10n/l10n.dart';
import '../../../../shared/ui/atoms/glass_icon_button.dart';

/// Pestañas de las secciones sobre la hoja (como las de un cuaderno de hojas). Clic cambia de sección; clic derecho o
/// doble clic abre la lista de secciones pegada a esa pestaña (renombrar, mover, borrar); "+" crea una sección.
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
    final g = GlassStyle.from(context);
    final nb = widget.nb;
    return SizedBox(
      height: 32,
      child: Center(
        child: SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(
            children: [
              for (final s in nb.sections) _tab(g, s, s.id == nb.activeSection.id),
              if (widget.onNew != null)
                GlassIconButton(
                  key: const Key('newSectionTab'),
                  icon: Symbols.add,
                  tooltip: context.l10n.deskNewSection,
                  onPressed: widget.onNew,
                ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _tab(GlassStyle g, Section s, bool active) => Builder(
    builder: (c) => GestureDetector(
      key: ValueKey('sectionTab-${s.id}'),
      onSecondaryTap: () => _list(c),
      child: Padding(
        padding: const EdgeInsets.only(right: 4),
        child: Material(
          color: active ? g.text.withValues(alpha: .09) : Colors.transparent,
          borderRadius: BorderRadius.circular(kGlassControlRadius),
          child: InkWell(
            borderRadius: BorderRadius.circular(kGlassControlRadius),
            onTap: () => _tap(c, s),
            child: Container(
              height: 32,
              constraints: const BoxConstraints(minWidth: 56, maxWidth: 200),
              padding: const EdgeInsets.symmetric(horizontal: 12),
              child: Center(
                widthFactor: 1,
                child: Text(
                  s.name,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, fontWeight: active ? FontWeight.w600 : FontWeight.w400, color: g.text),
                ),
              ),
            ),
          ),
        ),
      ),
    ),
  );
}
