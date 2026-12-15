import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../../l10n/l10n.dart';

/// Panel lateral derecho de escritorio (300 px): un selector Índice | Páginas arriba y, debajo, el panel elegido.
/// En un lienzo infinito no hay páginas: solo el índice, sin selector. [index] y [pages] arman los paneles de siempre
/// (con `embedded: true`, sin su propio ancho ni borde).
class DesktopSidePanel extends StatelessWidget {
  const DesktopSidePanel({
    super.key,
    required this.nb,
    required this.tab,
    required this.onTab,
    required this.index,
    required this.pages,
  });
  final Notebook nb;

  /// 0 = Índice, 1 = Páginas.
  final int tab;
  final ValueChanged<int> onTab;
  final Widget Function() index, pages;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final showPages = !nb.canvas && tab == 1;
    return Container(
      key: const Key('desktopSidePanel'),
      width: 300,
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(left: BorderSide(color: cs.outlineVariant)),
      ),
      child: Column(
        children: [
          if (!nb.canvas)
            Padding(
              padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
              child: Container(
                height: 28,
                padding: const EdgeInsets.all(2),
                decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(8)),
                child: Row(
                  children: [
                    _seg(context, const Key('sideTabIndex'), context.l10n.indexTitle, !showPages, () => onTab(0)),
                    _seg(context, const Key('sideTabPages'), context.l10n.notebookPages, showPages, () => onTab(1)),
                  ],
                ),
              ),
            ),
          Expanded(child: showPages ? pages() : index()),
        ],
      ),
    );
  }

  Widget _seg(BuildContext context, Key key, String label, bool on, VoidCallback onTap) {
    final cs = Theme.of(context).colorScheme;
    return Expanded(
      child: GestureDetector(
        key: key,
        behavior: HitTestBehavior.opaque,
        onTap: onTap,
        child: Container(
          alignment: Alignment.center,
          decoration: BoxDecoration(
            color: on ? cs.surface : Colors.transparent,
            borderRadius: BorderRadius.circular(6),
            boxShadow: on ? [BoxShadow(color: Colors.black.withValues(alpha: .12), blurRadius: 3, offset: const Offset(0, 1))] : null,
          ),
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12.5,
              fontWeight: on ? FontWeight.w500 : FontWeight.w400,
              color: on ? cs.onSurface : cs.onSurfaceVariant,
            ),
          ),
        ),
      ),
    );
  }
}
