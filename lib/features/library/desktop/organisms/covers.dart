import 'dart:math' as math;

import 'package:flutter/rendering.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';
import '../../../../io/thumbnails.dart';
import '../../../../l10n/l10n.dart';
import '../../../../shared/format.dart';
import '../../../../shared/widgets/auto_scroller.dart';
import '../../../../shared/widgets/sheet_thumb.dart';
import '../../library_drag.dart';
import '../atoms/library_tints.dart';
import '../molecules/book_tile.dart';
import '../molecules/folder_tile.dart';
import '../molecules/item_gesture.dart';

const _side = 12.0, _gap = 10.0, _top = 4.0;
const _folderW = 210.0, _folderH = 62.0, _bookW = 190.0, _bookH = 288.0;

/// Del bloque de carpetas al de cuadernos; con el margen de arriba de cada tapa se ven unos 28 px.
const _blockGap = 18.0;

/// La vista de portadas: las carpetas en fichas arriba y los cuadernos debajo. Las medidas son fijas para que las flechas puedan
/// moverse por la grilla ([move]) y traer a la vista lo elegido ([offsetOf]).
class LibraryCovers extends StatelessWidget {
  const LibraryCovers({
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
    required this.onColumns,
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

  /// Cuántas columnas de carpetas y de cuadernos entraron.
  final void Function(int folders, int notebooks) onColumns;
  final ValueChanged<String> onSelect;
  final ValueChanged<Folder> onOpenFolder;
  final ValueChanged<Notebook> onOpenNotebook;
  final void Function(BuildContext tile, Folder f) onFolderMenu;
  final void Function(BuildContext tile, Notebook nb) onNotebookMenu;
  final VoidCallback onHoldCancel;
  final void Function(LibraryDrag d, String? target) onDrop;

  static int _columns(double width, double tile) => math.max(1, (width + _gap) ~/ (tile + _gap));

  /// La columna (de [to]) donde cae el centro de la columna [col] (de [from]); las dos grillas ocupan el mismo ancho.
  static int _across(int col, int from, int to) => (2 * col + 1) * to ~/ (2 * from);

  /// Dónde queda el elemento [i] (carpetas primero) después de una flecha de [dx] o [dy].
  static int move(int i, int dx, int dy, {required int nf, required int nn, required int fcols, required int ncols}) {
    if (dx != 0) return (i + dx).clamp(0, nf + nn - 1);
    final inFolders = i < nf;
    final cols = inFolders ? fcols : ncols;
    final local = inFolders ? i : i - nf;
    final col = local % cols;
    final next = local + dy * cols;
    final n = inFolders ? nf : nn;
    if (next >= 0 && next < n) return (inFolders ? 0 : nf) + next;
    // la fila de abajo está incompleta: al último
    if (dy > 0 && local ~/ cols < (n - 1) ~/ cols) return (inFolders ? 0 : nf) + n - 1;
    // de un bloque al otro: las columnas no miden lo mismo, así que se busca la que queda debajo (o encima)
    if (dy > 0 && inFolders && nn > 0) return nf + math.min(_across(col, fcols, ncols), math.min(ncols, nn) - 1);
    if (dy < 0 && !inFolders && nf > 0) {
      final lastRow = (nf - 1) ~/ fcols * fcols;
      return math.min(lastRow + _across(col, ncols, fcols), nf - 1);
    }
    return i;
  }

  /// `(arriba, alto)` del elemento [i] dentro del contenido con scroll.
  static (double, double) offsetOf(int i, {required int nf, required int fcols, required int ncols}) {
    if (i < nf) return (_top + (i ~/ fcols) * (_folderH + _gap), _folderH);
    final foldersH = nf == 0 ? 0.0 : ((nf - 1) ~/ fcols + 1) * (_folderH + _gap) - _gap + _blockGap;
    return (_top + foldersH + ((i - nf) ~/ ncols) * (_bookH + _gap), _bookH);
  }

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final width = box.maxWidth - _side * 2;
      final fcols = _columns(width, _folderW), ncols = _columns(width, _bookW);
      onColumns(fcols, ncols);
      return CustomScrollView(
        key: scrollKey,
        controller: scroll,
        slivers: [
          const SliverPadding(padding: EdgeInsets.only(top: _top)),
          if (folders.isNotEmpty)
            SliverPadding(
              padding: EdgeInsets.fromLTRB(_side, 0, _side, notebooks.isEmpty ? _side : _blockGap),
              sliver: SliverGrid.builder(
                // las fichas también se reparten todo el ancho
                gridDelegate: _Grid(fcols, (width - (fcols - 1) * _gap) / fcols, _folderH),
                itemCount: folders.length,
                itemBuilder: (_, i) => _folder(context, folders[i]),
              ),
            ),
          if (notebooks.isNotEmpty)
            SliverPadding(
              padding: const EdgeInsets.fromLTRB(_side, 0, _side, _side),
              sliver: SliverGrid.builder(
                // las tapas se reparten todo el ancho
                gridDelegate: _Grid(ncols, (width - (ncols - 1) * _gap) / ncols, _bookH),
                itemCount: notebooks.length,
                itemBuilder: (_, i) => _notebook(context, notebooks[i]),
              ),
            ),
        ],
      );
    },
  );

  Widget _folder(BuildContext context, Folder f) => DropZone(
    key: Key('drop-${f.name}'),
    accepts: (d) => d.canDropOn(index, f.id),
    onDrop: (d) => onDrop(d, f.id),
    builder: (_, dropping) => ItemGesture(
      key: Key('folder-${f.name}'),
      drag: LibraryDrag.folder(f),
      auto: auto,
      onSelect: () => onSelect(f.id),
      onOpen: () => onOpenFolder(f),
      onMenu: (c) => onFolderMenu(c, f),
      onHoldCancel: onHoldCancel,
      builder: (_, hover) => FolderTile(
        color: folderTint(f),
        name: f.name,
        detail: searching ? index.pathLabel(f.parent) : context.l10n.libraryNotebookCount(index.notebookCount(f.id)),
        selected: selected == f.id,
        hover: hover,
        dropping: dropping,
      ),
    ),
  );

  Widget _notebook(BuildContext context, Notebook nb) {
    final l = context.l10n;
    final t = thumbs[nb.id];
    final date = nb.updated > 0 ? ' · ${fmtDate(l, nb.updated)}' : '';
    return ItemGesture(
      key: Key('nb-${nb.name}'),
      drag: LibraryDrag.notebook(nb),
      auto: auto,
      onSelect: () => onSelect(nb.id),
      onOpen: () => onOpenNotebook(nb),
      onMenu: (c) => onNotebookMenu(c, nb),
      onHoldCancel: onHoldCancel,
      builder: (_, hover) => BookTile(
        color: notebookTint(nb.id),
        page: t == null || nb.pin != null ? null : RepaintBoundary(child: SheetThumb(doc: t, source: source)),
        name: nb.name,
        detail: searching ? index.pathLabel(nb.folder) : '${l.librarySheetCount(nb.totalSheets)}$date',
        selected: selected == nb.id,
        hover: hover,
        locked: nb.pin != null,
        favoriteKey: nb.favorite ? Key('fav-${nb.id}') : null,
      ),
    );
  }
}

/// Columnas y medidas fijas.
class _Grid extends SliverGridDelegate {
  const _Grid(this.columns, this.width, this.height);
  final int columns;
  final double width, height;

  @override
  SliverGridLayout getLayout(SliverConstraints constraints) => SliverGridRegularTileLayout(
    crossAxisCount: columns,
    mainAxisStride: height + _gap,
    crossAxisStride: width + _gap,
    childMainAxisExtent: height,
    childCrossAxisExtent: math.min(width, constraints.crossAxisExtent),
    reverseCrossAxis: false,
  );

  @override
  bool shouldRelayout(_Grid old) => old.columns != columns || old.width != width || old.height != height;
}
