import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../app/thumbnails.dart';
import '../../core/domain/domain.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/auto_scroller.dart';
import 'folder_card.dart';
import 'library_drag.dart';
import 'notebook_card.dart';

/// Lo que se ve cuando no hay carpetas ni cuadernos que mostrar.
class LibraryEmpty extends StatelessWidget {
  const LibraryEmpty({super.key, required this.searching, required this.inFolder, this.favorites = false});
  final bool searching, inFolder;

  /// Es la vista Favoritos de la biblioteca de escritorio: explica cómo marcar uno.
  final bool favorites;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return SliverFillRemaining(
      hasScrollBody: false,
      child: Center(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(
              searching
                  ? Symbols.search_off
                  : favorites
                  ? Symbols.star
                  : Symbols.menu_book,
              size: 56,
              weight: 200,
              color: cs.onSurfaceVariant.withValues(alpha: .6),
            ),
            const SizedBox(height: 12),
            Text(
              searching
                  ? context.l10n.libraryEmptyNoResults
                  : favorites
                  ? context.l10n.libraryEmptyFavorites
                  : !inFolder
                  ? context.l10n.libraryEmptyNone
                  : context.l10n.libraryEmptyFolder,
              textAlign: TextAlign.center,
              style: TextStyle(color: cs.onSurfaceVariant, fontSize: 16),
            ),
          ],
        ),
      ),
    );
  }
}

/// Las carpetas: tarjetas que se mantienen apretadas (opciones), se arrastran y reciben lo que se suelta encima.
class LibraryFolderGrid extends StatelessWidget {
  const LibraryFolderGrid({
    super.key,
    required this.folders,
    required this.index,
    required this.searching,
    required this.pressed,
    required this.auto,
    required this.onOpen,
    required this.onDrop,
    required this.onHold,
    required this.onHoldCancel,
  });
  final List<Folder> folders;
  final NotesIndex index;
  final bool searching;

  /// Id de la carpeta o cuaderno mantenido (resaltado).
  final String? pressed;
  final AutoScroller auto;
  final void Function(String id) onOpen;
  final void Function(LibraryDrag d, String? target) onDrop;
  final void Function(BuildContext card, Folder f) onHold;
  final VoidCallback onHoldCancel;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: const EdgeInsets.fromLTRB(20, 12, 20, 0),
    sliver: SliverGrid(
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 300,
        mainAxisSpacing: 12,
        crossAxisSpacing: 14,
        mainAxisExtent: 76,
      ),
      delegate: SliverChildListDelegate([
        for (final f in folders)
          DropZone(
            key: Key('drop-${f.name}'),
            accepts: (d) => d.canDropOn(index, f.id),
            onDrop: (d) => onDrop(d, f.id),
            builder: (_, hovering) => DragSource(
              data: LibraryDrag.folder(f),
              onHold: (c) => onHold(c, f),
              onHoldCancel: onHoldCancel,
              onMove: auto.moved,
              onEnd: auto.stop,
              child: FolderCard(
                key: Key('folder-${f.name}'),
                folder: f,
                count: index.notebookCount(f.id),
                location: searching ? index.pathLabel(f.parent) : null,
                pressed: pressed == f.id,
                dropping: hovering,
                onTap: () => onOpen(f.id),
              ),
            ),
          ),
      ]),
    ),
  );
}

/// Los cuadernos: tarjetas con su miniatura.
class LibraryNotebookGrid extends StatelessWidget {
  const LibraryNotebookGrid({
    super.key,
    required this.notebooks,
    required this.index,
    required this.source,
    required this.thumbs,
    required this.searching,
    required this.pressed,
    required this.auto,
    required this.onOpen,
    required this.onHold,
    required this.onHoldCancel,
  });
  final List<Notebook> notebooks;
  final NotesIndex index;
  final Thumbnails source;
  final Map<String, NotebookDoc> thumbs;
  final bool searching;
  final String? pressed;
  final AutoScroller auto;
  final void Function(Notebook nb) onOpen;
  final void Function(BuildContext card, Notebook nb) onHold;
  final VoidCallback onHoldCancel;

  @override
  Widget build(BuildContext context) => SliverPadding(
    padding: const EdgeInsets.fromLTRB(20, 16, 20, 120),
    sliver: SliverGrid(
      gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
        maxCrossAxisExtent: 210,
        mainAxisSpacing: 22,
        crossAxisSpacing: 18,
        childAspectRatio: .58,
      ),
      delegate: SliverChildListDelegate([
        for (final nb in notebooks)
          DragSource(
            data: LibraryDrag.notebook(nb),
            onHold: (c) => onHold(c, nb),
            onHoldCancel: onHoldCancel,
            onMove: auto.moved,
            onEnd: auto.stop,
            child: NotebookCard(
              key: Key('nb-${nb.name}'),
              nb: nb,
              source: source,
              thumb: thumbs[nb.id],
              pressed: pressed == nb.id,
              location: searching ? index.pathLabel(nb.folder) : null,
              onTap: () => onOpen(nb),
            ),
          ),
      ]),
    ),
  );
}
