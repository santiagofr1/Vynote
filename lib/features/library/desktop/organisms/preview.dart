import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';
import '../../../../core/theme/glass_style.dart';
import '../../../../io/thumbnails.dart';
import '../../../../l10n/l10n.dart';
import '../../../../shared/format.dart';
import '../../../../shared/ui/atoms/glass_panel.dart';
import '../../../../shared/widgets/backgrounds.dart';
import '../../../../shared/widgets/sheet_thumb.dart';
import '../atoms/book_cover.dart';
import '../atoms/folder_art.dart';
import '../atoms/library_tints.dart';
import '../molecules/preview_action.dart';
import '../molecules/preview_data_row.dart';

/// Panel derecho: la tapa quieta de lo seleccionado, sus datos y todas las acciones (eliminar, al pie). Sin selección,
/// un aviso.
class LibraryPreview extends StatelessWidget {
  const LibraryPreview({
    super.key,
    required this.width,
    this.nb,
    this.folder,
    required this.index,
    required this.source,
    this.thumb,
    required this.onOpen,
    this.onFavorite,
    required this.onExport,
    required this.onRename,
    required this.onMove,
    this.onDuplicate,
    required this.onDelete,
  });
  final double width;

  /// Lo seleccionado: un cuaderno, una carpeta o nada.
  final Notebook? nb;
  final Folder? folder;
  final NotesIndex index;
  final Thumbnails source;

  /// Primera hoja del cuaderno (null mientras carga).
  final NotebookDoc? thumb;
  final VoidCallback onOpen, onExport, onRename, onMove, onDelete;

  /// Solo los cuadernos se duplican y se marcan como favoritos.
  final VoidCallback? onDuplicate, onFavorite;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    final l = context.l10n;
    final n = nb, f = folder;
    return GlassPanel(
      key: const Key('deskLibPreview'),
      width: width,
      padding: const EdgeInsets.all(12),
      child: n == null && f == null
          ? Center(
              child: Text(
                l.deskLibPickPreview,
                textAlign: TextAlign.center,
                style: TextStyle(fontSize: 13, color: g.muted),
              ),
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Expanded(
                  child: SingleChildScrollView(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Center(child: n != null ? _cover(context, n) : _folderCover(f!)),
                        const SizedBox(height: 14),
                        Text(
                          n?.name ?? f!.name,
                          key: const Key('deskLibPreviewName'),
                          style: TextStyle(fontSize: 17, fontWeight: FontWeight.w700, color: g.text),
                        ),
                        const SizedBox(height: 8),
                        ..._data(context),
                        const SizedBox(height: 14),
                        OutlinedButton.icon(
                          key: const Key('deskLibOpen'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: g.text,
                            backgroundColor: g.selected.withValues(alpha: g.selected.a * .75),
                            side: BorderSide(color: g.text.withValues(alpha: .16)),
                            minimumSize: const Size(0, 36),
                          ),
                          onPressed: onOpen,
                          icon: const Icon(Symbols.menu_book, size: 17, weight: 300),
                          label: Text(l.deskLibOpen),
                        ),
                        const SizedBox(height: 8),
                        if (onFavorite != null)
                          PreviewAction(
                            key: const Key('deskLibFavorite'),
                            icon: Symbols.star,
                            filled: n!.favorite,
                            label: n.favorite ? l.menuMoreFavoriteRemove : l.libraryOptFavoriteAdd,
                            onTap: onFavorite!,
                          ),
                        PreviewAction(
                          key: const Key('deskLibRename'),
                          icon: Symbols.edit,
                          label: l.deskLibRename,
                          shortcut: 'F2',
                          onTap: onRename,
                        ),
                        PreviewAction(
                          key: const Key('deskLibMove'),
                          icon: Symbols.drive_file_move,
                          label: l.deskLibMove,
                          onTap: onMove,
                        ),
                        if (onDuplicate != null)
                          PreviewAction(
                            key: const Key('deskLibDuplicate'),
                            icon: Symbols.content_copy,
                            label: l.deskLibDuplicate,
                            onTap: onDuplicate!,
                          ),
                        PreviewAction(
                          key: const Key('deskLibExport'),
                          icon: Symbols.ios_share,
                          label: l.deskLibExport,
                          onTap: onExport,
                        ),
                      ],
                    ),
                  ),
                ),
                Divider(height: 13, color: g.divider),
                PreviewAction(
                  key: const Key('deskLibDelete'),
                  icon: Symbols.delete,
                  label: n != null ? l.deskLibToTrash : l.deskLibDelete,
                  shortcut: l.deskLibDeleteKey,
                  danger: true,
                  onTap: onDelete,
                ),
              ],
            ),
    );
  }

  List<Widget> _data(BuildContext context) {
    final l = context.l10n;
    final n = nb, f = folder;
    final parent = index.pathLabel(n != null ? n.folder : f!.parent, home: l.deskLibLibrary);
    final updated = n?.updated ?? f!.updated;
    return [
      PreviewDataRow(label: l.deskLibDataFolder, value: parent),
      PreviewDataRow(
        label: l.deskLibDataContent,
        value: n != null
            ? '${l.librarySheetCount(n.totalSheets)}, ${l.deskLibSectionCount(n.sections.length)}'
            : '${l.libraryNotebookCount(index.notebookCount(f!.id))}, ${l.libraryFolderCount(index.childrenOf(f.id).length)}',
      ),
      if (updated > 0) PreviewDataRow(label: l.deskLibColModified, value: fmtDate(l, updated)),
      if (n != null) PreviewDataRow(label: l.deskLibDataPaper, value: _paper(l, n)),
    ];
  }

  String _paper(L l, Notebook n) {
    if (n.canvas) return l.newNotebookCanvas;
    final bg = [...backgrounds, ...templates].where((b) => b.$1 == n.bg).firstOrNull?.$3(l);
    final size = n.size.toUpperCase();
    return bg == null ? size : '$size, ${bg.toLowerCase()}';
  }

  Widget _cover(BuildContext context, Notebook n) {
    final t = thumb;
    final small = MediaQuery.sizeOf(context).height < 780;
    return SizedBox(
      key: Key(n.pin != null ? 'deskLibLocked' : 'deskLibCover'),
      width: small ? 106 : 146,
      height: small ? 150 : 206,
      child: BookCover(
        color: notebookTint(n.id),
        locked: n.pin != null,
        lockLabel: context.l10n.deskLibLocked,
        page: t == null || n.pin != null ? null : RepaintBoundary(child: SheetThumb(doc: t, source: source)),
      ),
    );
  }

  Widget _folderCover(Folder f) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: FolderArt(color: folderTint(f)),
  );
}
