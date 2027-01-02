import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';
import '../../../../core/theme/glass_style.dart';
import '../../../../l10n/l10n.dart';
import '../../../../shared/ui/atoms/glass_panel.dart';
import '../../../../shared/widgets/auto_scroller.dart';
import '../../../../sync/sync_controller.dart';
import '../../library_drag.dart';
import '../atoms/library_tints.dart';
import '../molecules/item_gesture.dart';
import '../molecules/sync_label.dart';
import '../molecules/trash_button.dart';
import '../molecules/tree_row.dart';

/// Panel izquierdo: Biblioteca, Favoritos, Recientes, las carpetas desplegables (con sus subcarpetas y cuadernos) y,
/// al pie, la Papelera y la sincronización. Las carpetas abren sus opciones con clic derecho y reciben lo que se
/// arrastra (Biblioteca = la raíz).
class LibrarySidePanel extends StatelessWidget {
  const LibrarySidePanel({
    super.key,
    required this.width,
    required this.index,
    required this.current,
    required this.filter,
    required this.selected,
    required this.expanded,
    required this.trashCount,
    required this.sync,
    required this.auto,
    required this.onHome,
    required this.onFilter,
    required this.onTrash,
    required this.onFolder,
    required this.onToggle,
    required this.onNewFolder,
    required this.onSelectNotebook,
    required this.onOpenNotebook,
    required this.onNotebookMenu,
    required this.onFolderMenu,
    required this.onHoldCancel,
    required this.onDrop,
    required this.onOpenSync,
  });
  final double width;
  final NotesIndex index;

  /// Carpeta abierta (null = inicio), filtro activo ('fav' | 'recent' | null) y lo seleccionado.
  final String? current, filter, selected;

  /// Carpetas desplegadas (ya incluye la rama de la carpeta actual).
  final Set<String> expanded;
  final int trashCount;
  final SyncController sync;
  final AutoScroller auto;
  final VoidCallback onHome, onTrash, onNewFolder, onHoldCancel, onOpenSync;
  final ValueChanged<String> onFilter, onFolder, onToggle;
  final ValueChanged<Notebook> onSelectNotebook, onOpenNotebook;
  final void Function(BuildContext row, Notebook nb) onNotebookMenu;
  final void Function(BuildContext row, Folder f) onFolderMenu;
  final void Function(LibraryDrag d, String? target) onDrop;

  Widget _icon(IconData icon, Color color, {double fill = 0}) => Icon(icon, size: 18, weight: 300, fill: fill, color: color);

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    final l = context.l10n;
    return GlassPanel(
      key: const Key('deskLibTreePanel'),
      width: width,
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Expanded(
            child: ListView(
              children: [
                DropZone(
                  accepts: (d) => d.canDropOn(index, null),
                  onDrop: (d) => onDrop(d, null),
                  builder: (_, hover) => TreeRow(
                    key: const Key('deskLibHome'),
                    leading: _icon(Symbols.home, g.text),
                    label: l.deskLibLibrary,
                    count: index.notebooks.length,
                    selected: current == null && filter == null,
                    dropping: hover,
                    onTap: onHome,
                  ),
                ),
                TreeRow(
                  key: const Key('deskLibFav'),
                  leading: _icon(Symbols.star, g.text),
                  label: l.deskLibFavorites,
                  count: index.notebooks.where((n) => n.favorite).length,
                  selected: filter == 'fav',
                  onTap: () => onFilter('fav'),
                ),
                TreeRow(
                  key: const Key('deskLibRecent'),
                  leading: _icon(Symbols.schedule, g.text),
                  label: l.deskLibRecent,
                  selected: filter == 'recent',
                  onTap: () => onFilter('recent'),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 16, 10, 4),
                  child: Text(l.deskLibFolders, style: TextStyle(fontSize: 12, color: g.muted)),
                ),
                ..._level(context, null),
                TreeRow(
                  key: const Key('deskLibTreeNewFolder'),
                  leading: _icon(Symbols.add, g.muted),
                  label: l.deskLibNewFolder,
                  muted: true,
                  selected: false,
                  onTap: onNewFolder,
                ),
              ],
            ),
          ),
          Container(
            margin: const EdgeInsets.only(top: 6),
            padding: const EdgeInsets.only(top: 6),
            decoration: BoxDecoration(border: Border(top: BorderSide(color: g.divider))),
            child: TrashButton(
              key: const Key('deskLibTrash'),
              label: l.trashTitle,
              detail: trashCount == 0 ? l.deskLibTrashEmpty : l.libraryNotebookCount(trashCount),
              onTap: onTrash,
            ),
          ),
          SyncLabel(sync: sync, onTap: onOpenSync),
        ],
      ),
    );
  }

  /// Las carpetas hijas de [parent], cada una seguida de su rama si está desplegada.
  List<Widget> _level(BuildContext context, String? parent) {
    final out = <Widget>[];
    final folders = [...index.childrenOf(parent)]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    for (final f in folders) {
      final open = expanded.contains(f.id);
      out.add(
        DropZone(
          accepts: (d) => d.canDropOn(index, f.id),
          onDrop: (d) => onDrop(d, f.id),
          builder: (_, hover) => Builder(
            builder: (rowCtx) => GestureDetector(
              onSecondaryTapUp: (_) => onFolderMenu(rowCtx, f),
              child: TreeRow(
                key: Key('deskLibTree-${f.id}'),
                leading: _icon(Symbols.folder, folderTint(f), fill: 1),
                label: f.name,
                count: index.notebooksIn(f.id).length,
                open: open,
                selected: filter == null && current == f.id,
                dropping: hover,
                onTap: () => onFolder(f.id),
                onToggle: () => onToggle(f.id),
                toggleKey: Key('deskLibToggle-${f.id}'),
                toggleTooltip: open ? context.l10n.deskLibCollapse : context.l10n.deskLibExpand,
              ),
            ),
          ),
        ),
      );
      if (open) out.add(_branch(context, f));
    }
    return out;
  }

  /// Lo de adentro de una carpeta desplegada: subcarpetas y cuadernos, con una raya a la izquierda.
  Widget _branch(BuildContext context, Folder f) {
    final g = GlassStyle.from(context);
    final notebooks = [...index.notebooksIn(f.id)]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    return Container(
      margin: const EdgeInsets.only(left: 18, bottom: 4),
      padding: const EdgeInsets.only(left: 8),
      decoration: BoxDecoration(border: Border(left: BorderSide(color: g.text.withValues(alpha: .13)))),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          ..._level(context, f.id),
          for (final nb in notebooks)
            ItemGesture(
              key: Key('deskLibTreeNb-${nb.id}'),
              drag: LibraryDrag.notebook(nb),
              auto: auto,
              onSelect: () => onSelectNotebook(nb),
              onOpen: () => onOpenNotebook(nb),
              onMenu: (c) => onNotebookMenu(c, nb),
              onHoldCancel: onHoldCancel,
              builder: (_, _) => TreeRow(
                leading: Container(
                  width: 9,
                  height: 12,
                  decoration: BoxDecoration(
                    color: notebookTint(nb.id),
                    borderRadius: const BorderRadius.horizontal(right: Radius.circular(2)),
                  ),
                ),
                label: nb.name,
                height: 30,
                selected: selected == nb.id,
                onTap: null,
              ),
            ),
          if (notebooks.isEmpty && index.childrenOf(f.id).isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              child: Text(context.l10n.deskLibTrashEmpty, style: TextStyle(fontSize: 12, color: g.muted)),
            ),
        ],
      ),
    );
  }
}
