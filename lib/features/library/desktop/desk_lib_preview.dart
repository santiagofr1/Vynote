import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../app/thumbnails.dart';
import '../../../core/domain/domain.dart';
import '../../../l10n/l10n.dart';
import '../../../shared/widgets/sheet_thumb.dart';

/// Panel derecho de la biblioteca de escritorio (300 px, solo en la vista Lista): vista previa de lo seleccionado, sus
/// datos y las acciones (abrir, exportar, cambiar nombre, mover, duplicar, eliminar). Sin selección, un aviso.
class DeskLibPreview extends StatelessWidget {
  const DeskLibPreview({
    super.key,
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

  /// Lo seleccionado: un cuaderno, una carpeta o nada.
  final Notebook? nb;
  final Folder? folder;
  final NotesIndex index;
  final Thumbnails source;

  /// Primera hoja del cuaderno (null mientras carga).
  final NotebookDoc? thumb;
  final VoidCallback onOpen, onExport, onRename, onMove, onDelete;

  /// Solo los cuadernos se duplican.
  final VoidCallback? onDuplicate;

  /// Marca o desmarca el cuaderno como favorito (null en carpetas).
  final VoidCallback? onFavorite;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l = context.l10n;
    final n = nb, f = folder;
    return Container(
      key: const Key('deskLibPreview'),
      width: 300,
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(left: BorderSide(color: cs.outlineVariant)),
      ),
      child: n == null && f == null
          ? Center(
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Text(
                  l.deskLibPickPreview,
                  textAlign: TextAlign.center,
                  style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant),
                ),
              ),
            )
          : SingleChildScrollView(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Center(child: n != null ? _cover(context, n) : _folderIcon(cs, f!)),
                  const SizedBox(height: 14),
                  Text(
                    n?.name ?? f!.name,
                    key: const Key('deskLibPreviewName'),
                    style: TextStyle(fontSize: 16, fontWeight: FontWeight.w500, color: cs.onSurface),
                  ),
                  const SizedBox(height: 14),
                  Text(_info(context, n, f), style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant)),
                  const SizedBox(height: 14),
                  Row(
                    children: [
                      Expanded(
                        child: FilledButton(
                          key: const Key('deskLibOpen'),
                          style: _btn,
                          onPressed: onOpen,
                          child: Text(l.deskLibOpen),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Expanded(
                        child: OutlinedButton(
                          key: const Key('deskLibExport'),
                          style: _btn,
                          onPressed: onExport,
                          child: Text(l.deskLibExport),
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (n != null && onFavorite != null)
                    _action(
                      cs,
                      const Key('deskLibFavorite'),
                      n.favorite ? l.menuMoreFavoriteRemove : l.libraryOptFavoriteAdd,
                      onFavorite!,
                      icon: Symbols.star,
                      iconFill: n.favorite,
                    ),
                  _action(cs, const Key('deskLibRename'), l.deskLibRename, onRename, hint: 'F2'),
                  _action(cs, const Key('deskLibMove'), l.deskLibMove, onMove),
                  if (onDuplicate != null) _action(cs, const Key('deskLibDuplicate'), l.deskLibDuplicate, onDuplicate!),
                  _action(cs, const Key('deskLibDelete'), l.deskLibDelete, onDelete, hint: 'Del', danger: true),
                ],
              ),
            ),
    );
  }

  static final _btn = ButtonStyle(
    minimumSize: const WidgetStatePropertyAll(Size(0, 34)),
    padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10)),
    shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(8))),
  );

  /// "N hojas · M secciones · fecha" o "N cuadernos · M carpetas".
  String _info(BuildContext context, Notebook? n, Folder? f) {
    final l = context.l10n;
    if (n != null) {
      final date = n.updated > 0 ? fmtDate(l, n.updated) : '';
      return [
        l.librarySheetCount(n.totalSheets),
        l.deskLibSectionCount(n.sections.length),
        if (date.isNotEmpty) date,
      ].join(' · ');
    }
    return '${l.libraryNotebookCount(index.notebookCount(f!.id))} · ${l.libraryFolderCount(index.childrenOf(f.id).length)}';
  }

  Widget _cover(BuildContext context, Notebook n) {
    final cs = Theme.of(context).colorScheme;
    final l = context.l10n;
    final t = thumb;
    final radius = BorderRadius.circular(4);
    final shadow = [BoxShadow(color: Colors.black.withValues(alpha: .18), blurRadius: 14, offset: const Offset(0, 4))];
    if (n.pin != null) {
      return Container(
        key: const Key('deskLibLocked'),
        height: 300,
        width: 212,
        decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: radius, boxShadow: shadow),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(Symbols.lock, size: 44, weight: 200, color: cs.onSurfaceVariant),
            const SizedBox(height: 8),
            Text(l.deskLibLocked, style: TextStyle(fontSize: 14, color: cs.onSurfaceVariant)),
          ],
        ),
      );
    }
    return Container(
      key: const Key('deskLibCover'),
      height: 300,
      decoration: BoxDecoration(
        color: const Color(0xFFFFFEFB),
        borderRadius: radius,
        boxShadow: shadow,
        border: Border.all(color: cs.outlineVariant.withValues(alpha: .6)),
      ),
      clipBehavior: Clip.antiAlias,
      child: AspectRatio(
        aspectRatio: kW / kSheetH,
        child: t == null
            ? const SizedBox.shrink()
            : RepaintBoundary(
                child: SheetThumb(doc: t, source: source),
              ),
      ),
    );
  }

  Widget _folderIcon(ColorScheme cs, Folder f) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 24),
    child: Icon(
      Symbols.folder,
      size: 96,
      fill: 1,
      weight: 200,
      color: (f.color != null ? parseColor(f.color!) : cs.primary).withValues(alpha: .6),
    ),
  );

  Widget _action(
    ColorScheme cs,
    Key key,
    String label,
    VoidCallback onTap, {
    String? hint,
    bool danger = false,
    IconData? icon,
    bool iconFill = false,
  }) {
    final color = danger ? cs.error : cs.onSurface;
    return TextButton(
      key: key,
      style: TextButton.styleFrom(
        alignment: Alignment.centerLeft,
        minimumSize: const Size(0, 34),
        padding: const EdgeInsets.symmetric(horizontal: 10),
        foregroundColor: color,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
      ),
      onPressed: onTap,
      child: Row(
        children: [
          Expanded(child: Text(label, style: const TextStyle(fontSize: 13))),
          if (icon != null)
            Icon(icon, size: 16, fill: iconFill ? 1 : 0, color: iconFill ? cs.primary : cs.onSurfaceVariant),
          if (hint != null) Text(hint, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
        ],
      ),
    );
  }
}
