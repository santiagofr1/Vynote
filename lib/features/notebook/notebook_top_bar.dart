import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/domain.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/sync_indicator.dart';
import '../../sync/sync_controller.dart';

/// Barra de arriba del cuaderno: volver, título o búsqueda, y los botones (insertar, índice, hojas, marcador, ⋮).
class NotebookTopBar extends StatelessWidget {
  const NotebookTopBar({
    super.key,
    required this.nb,
    required this.title,
    required this.searchField,
    required this.searching,
    required this.compact,
    required this.reading,
    required this.indexOpen,
    required this.pagesOpen,
    required this.bookmarkRefresh,
    required this.bookmarked,
    required this.hasDoc,
    required this.onBack,
    required this.onCloseSearch,
    required this.onToggleReading,
    required this.onInsert,
    required this.onToggleIndex,
    required this.onTogglePages,
    required this.onSections,
    required this.onFullscreen,
    required this.onBookmark,
    required this.onMore,
    this.sync,
    this.onOpenSync,
  });
  final Notebook nb;
  final Widget title, searchField;
  final bool searching, compact, reading, indexOpen, pagesOpen, hasDoc;

  /// Cambia cuando puede cambiar el marcador de la hoja que se ve; [bookmarked] dice si la hoja tiene marcador.
  final Listenable bookmarkRefresh;
  final bool Function() bookmarked;
  final SyncController? sync;
  final VoidCallback? onOpenSync;
  final VoidCallback onBack, onCloseSearch, onToggleReading, onToggleIndex, onTogglePages, onFullscreen, onBookmark;

  /// Los menús se anclan en la esquina inferior derecha del botón ([at], global).
  final void Function(Offset at) onInsert, onMore;
  final void Function(Offset at) onSections;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      height: 60,
      padding: const EdgeInsets.symmetric(horizontal: 6),
      color: cs.surfaceContainerLow,
      child: Row(
        children: [
          IconButton(
            key: const Key('back'),
            tooltip: context.l10n.notebookBack,
            onPressed: onBack,
            icon: Icon(Symbols.arrow_back, weight: 300, color: cs.onSurface),
          ),
          // el título lleva 4 px de relleno propio: así su texto queda donde estaba
          SizedBox(width: searching ? 4 : 0),
          Expanded(child: searching ? searchField : title),
          if (searching)
            _BarButton(Symbols.close, context.l10n.notebookSearchClose, onCloseSearch)
          else ...[
            if (sync != null && onOpenSync != null) SyncIndicator(sync: sync!, onTap: onOpenSync!, compact: true),
            if (!compact)
              _BarButton(
                Symbols.menu_book,
                reading ? context.l10n.menuMoreReadingExit : context.l10n.menuMoreReading,
                onToggleReading,
                on: reading,
                buttonKey: const Key('reading'),
              ),
            _MenuButton(Symbols.add, context.l10n.notebookInsert, const Key('insert'), onInsert),
            _BarButton(
              Symbols.toc,
              context.l10n.notebookIndexTooltip,
              onToggleIndex,
              on: indexOpen,
              buttonKey: const Key('indexBtn'),
            ),
            if (nb.canvas)
              // sin panel de hojas: las secciones (cada una es otro lienzo) se abren desde acá
              _MenuButton(Symbols.layers, context.l10n.notebookSections, const Key('sectionsBtn'), onSections)
            else
              _BarButton(
                Symbols.view_sidebar,
                context.l10n.notebookPages,
                onTogglePages,
                on: pagesOpen,
                buttonKey: const Key('pagesBtn'),
              ),
            if (!compact) _BarButton(Symbols.open_in_full, context.l10n.menuMoreFullscreen, onFullscreen),
            if (!compact)
              ListenableBuilder(
                listenable: bookmarkRefresh,
                builder: (_, _) {
                  final on = hasDoc && bookmarked();
                  return Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 1),
                    child: IconButton(
                      key: const Key('bookmarkSheet'),
                      tooltip: on ? context.l10n.menuMoreBookmarkRemove : context.l10n.menuMoreBookmarkAdd,
                      onPressed: hasDoc ? onBookmark : null,
                      style: IconButton.styleFrom(
                        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                      ),
                      icon: Icon(
                        Symbols.bookmark,
                        size: 22,
                        weight: on ? 400 : 300,
                        fill: on ? 1 : 0,
                        color: on ? cs.primary : cs.onSurfaceVariant,
                      ),
                    ),
                  );
                },
              ),
            _MenuButton(Symbols.more_vert, context.l10n.notebookMore, const Key('more'), onMore),
          ],
        ],
      ),
    );
  }
}

/// Botón de ícono de la barra; [on] lo deja marcado.
class _BarButton extends StatelessWidget {
  const _BarButton(this.icon, this.tooltip, this.onPressed, {this.on = false, this.buttonKey});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;
  final bool on;
  final Key? buttonKey;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 1),
      child: IconButton(
        key: buttonKey,
        tooltip: tooltip,
        onPressed: onPressed,
        isSelected: on,
        style: IconButton.styleFrom(
          backgroundColor: on ? cs.secondaryContainer : null,
          shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
        ),
        icon: Icon(icon, size: 22, weight: on ? 400 : 300, color: on ? cs.onSecondaryContainer : cs.onSurfaceVariant),
      ),
    );
  }
}

/// Botón que abre un menú anclado en su esquina inferior derecha.
class _MenuButton extends StatelessWidget {
  const _MenuButton(this.icon, this.tooltip, this.buttonKey, this.open);
  final IconData icon;
  final String tooltip;
  final Key buttonKey;
  final void Function(Offset at) open;

  @override
  Widget build(BuildContext context) => Builder(
    builder: (c) => _BarButton(icon, tooltip, () {
      final b = c.findRenderObject() as RenderBox;
      open(b.localToGlobal(b.size.bottomRight(Offset.zero)));
    }, buttonKey: buttonKey),
  );
}
