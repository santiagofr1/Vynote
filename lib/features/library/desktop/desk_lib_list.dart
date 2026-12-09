import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../app/thumbnails.dart';
import '../../../core/domain/domain.dart';
import '../../../l10n/l10n.dart';
import '../../../shared/widgets/auto_scroller.dart';
import '../../../shared/widgets/sheet_thumb.dart';
import '../library_drag.dart';

/// Alto de una fila de la lista (px); el scroll con las flechas se calcula con esto.
const kDeskLibRowHeight = 52.0;
const _kPagesW = 110.0, _kDateW = 150.0;

/// La tabla de la biblioteca de escritorio: encabezado (Nombre · Hojas · Modificado) y una fila por carpeta y por
/// cuaderno. Un clic selecciona, doble clic abre, y el clic derecho o mantener apretado abre las opciones; las filas
/// se pueden arrastrar a una carpeta (y las de carpetas reciben lo que se suelta).
class DeskLibList extends StatelessWidget {
  const DeskLibList({
    super.key,
    required this.folders,
    required this.notebooks,
    required this.index,
    required this.thumbs,
    required this.source,
    required this.selected,
    required this.searching,
    required this.scroll,
    required this.scrollKey,
    required this.auto,
    required this.onSelect,
    required this.onOpenFolder,
    required this.onOpenNotebook,
    required this.onFolderMenu,
    required this.onNotebookMenu,
    required this.onHoldCancel,
    required this.onDrop,
  });
  final List<Folder> folders;
  final List<Notebook> notebooks;
  final NotesIndex index;
  final Map<String, NotebookDoc> thumbs;
  final Thumbnails source;
  final String? selected;
  final bool searching;
  final ScrollController scroll;
  final GlobalKey scrollKey;
  final AutoScroller auto;
  final ValueChanged<String> onSelect;
  final ValueChanged<Folder> onOpenFolder;
  final ValueChanged<Notebook> onOpenNotebook;
  final void Function(BuildContext row, Folder f) onFolderMenu;
  final void Function(BuildContext row, Notebook nb) onNotebookMenu;
  final VoidCallback onHoldCancel;
  final void Function(LibraryDrag d, String? target) onDrop;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l = context.l10n;
    final head = TextStyle(fontSize: 12, color: cs.onSurfaceVariant);
    final nf = folders.length;
    return Column(
      children: [
        Container(
          height: 30,
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: cs.outlineVariant)),
          ),
          child: Row(
            children: [
              Expanded(child: Text(l.deskLibColName, style: head)),
              SizedBox(
                width: _kPagesW,
                child: Text(l.deskLibColPages, style: head),
              ),
              SizedBox(
                width: _kDateW,
                child: Text(l.deskLibColModified, style: head),
              ),
            ],
          ),
        ),
        Expanded(
          child: ListView.builder(
            key: scrollKey,
            controller: scroll,
            itemExtent: kDeskLibRowHeight,
            itemCount: nf + notebooks.length,
            itemBuilder: (ctx, i) => i < nf ? _folderRow(ctx, folders[i]) : _notebookRow(ctx, notebooks[i - nf]),
          ),
        ),
      ],
    );
  }

  Widget _folderRow(BuildContext context, Folder f) {
    final cs = Theme.of(context).colorScheme;
    return DropZone(
      accepts: (d) => d.canDropOn(index, f.id),
      onDrop: (d) => onDrop(d, f.id),
      builder: (_, hover) => _Row(
        key: Key('deskLibRow-${f.id}'),
        drag: LibraryDrag.folder(f),
        selected: selected == f.id,
        dropping: hover,
        onSelect: () => onSelect(f.id),
        onOpen: () => onOpenFolder(f),
        onMenu: (c) => onFolderMenu(c, f),
        onHoldCancel: onHoldCancel,
        auto: auto,
        leading: Icon(
          Symbols.folder,
          size: 28,
          fill: 1,
          weight: 300,
          color: (f.color != null ? parseColor(f.color!) : cs.primary).withValues(alpha: .6),
        ),
        name: f.name,
        subtitle: searching ? index.pathLabel(f.parent) : null,
        pages: context.l10n.libraryNotebookCount(index.notebookCount(f.id)),
        date: '',
      ),
    );
  }

  Widget _notebookRow(BuildContext context, Notebook nb) {
    final cs = Theme.of(context).colorScheme;
    final t = thumbs[nb.id];
    return _Row(
      key: Key('deskLibRow-${nb.id}'),
      drag: LibraryDrag.notebook(nb),
      selected: selected == nb.id,
      onSelect: () => onSelect(nb.id),
      onOpen: () => onOpenNotebook(nb),
      onMenu: (c) => onNotebookMenu(c, nb),
      onHoldCancel: onHoldCancel,
      auto: auto,
      leading: Container(
        width: 30,
        height: 40,
        decoration: BoxDecoration(
          color: nb.pin != null || t == null ? cs.surfaceContainerHighest : const Color(0xFFFFFEFB),
          borderRadius: BorderRadius.circular(3),
          border: Border.all(color: cs.outlineVariant),
        ),
        clipBehavior: Clip.antiAlias,
        child: nb.pin != null
            ? Icon(Symbols.lock, size: 16, weight: 300, color: cs.onSurfaceVariant)
            : t == null
            ? null
            : RepaintBoundary(
                child: SheetThumb(doc: t, source: source),
              ),
      ),
      name: nb.name,
      favorite: nb.favorite,
      locked: nb.pin != null,
      subtitle: searching ? index.pathLabel(nb.folder) : null,
      pages: '${nb.totalSheets}',
      date: nb.updated > 0 ? fmtDate(context.l10n, nb.updated) : '',
    );
  }
}

/// Una fila de la tabla: ícono o miniatura, nombre (con estrella y candado), hojas y fecha.
class _Row extends StatelessWidget {
  const _Row({
    super.key,
    required this.drag,
    required this.selected,
    required this.onSelect,
    required this.onOpen,
    required this.onMenu,
    required this.onHoldCancel,
    required this.auto,
    required this.leading,
    required this.name,
    required this.pages,
    required this.date,
    this.subtitle,
    this.favorite = false,
    this.locked = false,
    this.dropping = false,
  });
  final LibraryDrag drag;
  final bool selected, favorite, locked, dropping;
  final VoidCallback onSelect, onOpen, onHoldCancel;
  final void Function(BuildContext row) onMenu;
  final AutoScroller auto;
  final Widget leading;
  final String name, pages, date;
  final String? subtitle;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final isNb = drag.nb != null;
    return DragSource(
      data: drag,
      onHold: onMenu,
      onHoldCancel: onHoldCancel,
      onMove: auto.moved,
      onEnd: auto.stop,
      child: Listener(
        // el clic selecciona al apretar (no espera a ver si es doble); con el derecho también
        behavior: HitTestBehavior.translucent,
        onPointerDown: (_) => onSelect(),
        child: Container(
          decoration: BoxDecoration(
            border: Border(bottom: BorderSide(color: cs.outlineVariant.withValues(alpha: .6))),
          ),
          child: Material(
            color: dropping
                ? cs.primary.withValues(alpha: .14)
                : selected
                ? cs.secondaryContainer
                : Colors.transparent,
            child: InkWell(
              hoverColor: cs.onSurface.withValues(alpha: .05),
              onTap: () {},
              onDoubleTap: onOpen,
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 20),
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
                                  style: TextStyle(
                                    fontSize: 14,
                                    fontWeight: isNb ? FontWeight.w500 : FontWeight.w400,
                                    color: selected ? cs.onSecondaryContainer : cs.onSurface,
                                  ),
                                ),
                              ),
                              if (favorite) ...[
                                const SizedBox(width: 6),
                                Icon(
                                  Symbols.star,
                                  key: Key('deskLibFavMark-${drag.id}'),
                                  size: 15,
                                  fill: 1,
                                  color: cs.primary,
                                ),
                              ],
                              if (locked) ...[
                                const SizedBox(width: 6),
                                Icon(Symbols.lock, size: 15, weight: 300, color: cs.onSurfaceVariant),
                              ],
                            ],
                          ),
                          if (subtitle != null)
                            Text(
                              subtitle!,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant),
                            ),
                        ],
                      ),
                    ),
                    SizedBox(
                      width: _kPagesW,
                      child: Text(pages, maxLines: 1, style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
                    ),
                    SizedBox(
                      width: _kDateW,
                      child: Text(date, maxLines: 1, style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
