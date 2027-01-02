import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';
import '../../../../core/theme/glass_style.dart';
import '../../../../io/thumbnails.dart';
import '../../../../l10n/l10n.dart';
import '../../../../shared/format.dart';
import '../../../../shared/widgets/auto_scroller.dart';
import '../../../../shared/widgets/sheet_thumb.dart';
import '../../library_drag.dart';
import '../atoms/library_tints.dart';
import '../molecules/item_gesture.dart';
import '../molecules/list_row.dart';

/// Alto de una fila de la lista (px); el scroll con las flechas se calcula con esto.
const kDeskLibRowHeight = 52.0;

/// La vista lista: encabezado (Nombre · Hojas · Modificado) y una fila por carpeta y por cuaderno.
class LibraryList extends StatelessWidget {
  const LibraryList({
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
    final g = GlassStyle.from(context);
    final l = context.l10n;
    final head = TextStyle(fontSize: 12, color: g.muted);
    final nf = folders.length;
    return Column(
      children: [
        Container(
          height: 30,
          padding: const EdgeInsets.symmetric(horizontal: 20),
          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: g.divider))),
          child: Row(
            children: [
              Expanded(child: Text(l.deskLibColName, style: head)),
              SizedBox(width: kListPagesW, child: Text(l.deskLibColPages, style: head)),
              SizedBox(width: kListDateW, child: Text(l.deskLibColModified, style: head)),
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

  Widget _folderRow(BuildContext context, Folder f) => DropZone(
    accepts: (d) => d.canDropOn(index, f.id),
    onDrop: (d) => onDrop(d, f.id),
    builder: (_, dropping) => ItemGesture(
      key: Key('deskLibRow-${f.id}'),
      drag: LibraryDrag.folder(f),
      auto: auto,
      onSelect: () => onSelect(f.id),
      onOpen: () => onOpenFolder(f),
      onMenu: (c) => onFolderMenu(c, f),
      onHoldCancel: onHoldCancel,
      builder: (_, hover) => ListRow(
        leading: Icon(Symbols.folder, size: 28, fill: 1, weight: 300, color: folderTint(f)),
        name: f.name,
        subtitle: searching ? index.pathLabel(f.parent) : null,
        pages: context.l10n.libraryNotebookCount(index.notebookCount(f.id)),
        date: '',
        selected: selected == f.id,
        hover: hover,
        dropping: dropping,
      ),
    ),
  );

  Widget _notebookRow(BuildContext context, Notebook nb) {
    final g = GlassStyle.from(context);
    final t = thumbs[nb.id];
    return ItemGesture(
      key: Key('deskLibRow-${nb.id}'),
      drag: LibraryDrag.notebook(nb),
      auto: auto,
      onSelect: () => onSelect(nb.id),
      onOpen: () => onOpenNotebook(nb),
      onMenu: (c) => onNotebookMenu(c, nb),
      onHoldCancel: onHoldCancel,
      builder: (_, hover) => ListRow(
        leading: Container(
          width: 30,
          height: 40,
          decoration: BoxDecoration(
            color: nb.pin != null || t == null ? g.track : const Color(0xFFFFFEFB),
            borderRadius: BorderRadius.circular(3),
          ),
          foregroundDecoration: BoxDecoration(
            borderRadius: BorderRadius.circular(3),
            border: Border.all(color: g.edge),
          ),
          clipBehavior: Clip.antiAlias,
          child: Stack(
            fit: StackFit.expand,
            children: [
              if (nb.pin != null)
                Icon(Symbols.lock, size: 16, weight: 300, color: g.muted)
              else if (t != null)
                RepaintBoundary(child: SheetThumb(doc: t, source: source)),
              Align(
                alignment: Alignment.centerLeft,
                child: Container(width: 4, color: notebookTint(nb.id)),
              ),
            ],
          ),
        ),
        name: nb.name,
        favoriteKey: nb.favorite ? Key('deskLibFavMark-${nb.id}') : null,
        locked: nb.pin != null,
        subtitle: searching ? index.pathLabel(nb.folder) : null,
        pages: '${nb.totalSheets}',
        date: nb.updated > 0 ? fmtDate(context.l10n, nb.updated) : '',
        selected: selected == nb.id,
        hover: hover,
      ),
    );
  }
}
