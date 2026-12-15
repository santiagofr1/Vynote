import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../../l10n/l10n.dart';
import '../library_drag.dart';

/// Panel izquierdo de la biblioteca de escritorio (240 px): Biblioteca, Favoritos y Recientes, y debajo el árbol de
/// todas las carpetas. Cada carpeta se pliega o despliega, muestra cuántos cuadernos tiene directamente, abre sus
/// opciones con el clic derecho y recibe lo que se arrastra encima.
class DeskLibTree extends StatelessWidget {
  const DeskLibTree({
    super.key,
    required this.index,
    required this.current,
    required this.filter,
    required this.expanded,
    required this.onHome,
    required this.onFilter,
    required this.onTrash,
    required this.onFolder,
    required this.onToggle,
    required this.onFolderMenu,
    required this.onDrop,
  });
  final NotesIndex index;

  /// Carpeta abierta (null = inicio) y filtro activo ('fav' | 'recent' | null).
  final String? current, filter;

  /// Carpetas desplegadas (ya incluye la rama de la carpeta actual).
  final Set<String> expanded;
  final VoidCallback onHome, onTrash;
  final ValueChanged<String> onFilter, onFolder, onToggle;
  final void Function(BuildContext row, Folder f) onFolderMenu;
  final void Function(LibraryDrag d, String? target) onDrop;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l = context.l10n;
    final atHome = current == null && filter == null;
    return Container(
      key: const Key('deskLibTreePanel'),
      width: 240,
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(right: BorderSide(color: cs.outlineVariant)),
      ),
      child: ListView(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 12),
        children: [
          DropZone(
            accepts: (d) => d.canDropOn(index, null),
            onDrop: (d) => onDrop(d, null),
            builder: (_, hover) => _NavRow(
              key: const Key('deskLibHome'),
              icon: Symbols.home,
              label: l.deskLibLibrary,
              selected: atHome,
              dropping: hover,
              onTap: onHome,
            ),
          ),
          _NavRow(
            key: const Key('deskLibFav'),
            icon: Symbols.star,
            label: l.deskLibFavorites,
            selected: filter == 'fav',
            onTap: () => onFilter('fav'),
          ),
          _NavRow(
            key: const Key('deskLibRecent'),
            icon: Symbols.schedule,
            label: l.deskLibRecent,
            selected: filter == 'recent',
            onTap: () => onFilter('recent'),
          ),
          _NavRow(
            key: const Key('deskLibTrash'),
            icon: Symbols.delete,
            label: l.trashTitle,
            selected: false,
            onTap: onTrash,
          ),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 8),
            child: Divider(height: 1, color: cs.outlineVariant),
          ),
          ..._level(context, null, 0),
        ],
      ),
    );
  }

  /// Las filas de las carpetas hijas de [parent], cada una seguida de su rama si está desplegada.
  List<Widget> _level(BuildContext context, String? parent, int depth) {
    final out = <Widget>[];
    final folders = [...index.childrenOf(parent)]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    for (final f in folders) {
      final kids = index.childrenOf(f.id);
      final open = expanded.contains(f.id);
      out.add(
        DropZone(
          accepts: (d) => d.canDropOn(index, f.id),
          onDrop: (d) => onDrop(d, f.id),
          builder: (_, hover) => Builder(
            builder: (rowCtx) => GestureDetector(
              onSecondaryTapUp: (_) => onFolderMenu(rowCtx, f),
              child: _NavRow(
                key: Key('deskLibTree-${f.id}'),
                icon: Symbols.folder,
                label: f.name,
                depth: depth,
                count: index.notebooksIn(f.id).length,
                hasKids: kids.isNotEmpty,
                open: open,
                selected: filter == null && current == f.id,
                dropping: hover,
                onTap: () => onFolder(f.id),
                onToggle: () => onToggle(f.id),
                toggleKey: Key('deskLibToggle-${f.id}'),
              ),
            ),
          ),
        ),
      );
      if (open) out.addAll(_level(context, f.id, depth + 1));
    }
    return out;
  }
}

/// Una fila del panel: sangría por nivel, flechita, ícono, nombre y (carpetas) la cantidad de cuadernos.
class _NavRow extends StatelessWidget {
  const _NavRow({
    super.key,
    required this.icon,
    required this.label,
    required this.selected,
    required this.onTap,
    this.depth = 0,
    this.count,
    this.hasKids = false,
    this.open = false,
    this.dropping = false,
    this.onToggle,
    this.toggleKey,
  });
  final IconData icon;
  final String label;
  final bool selected, hasKids, open, dropping;
  final int depth;
  final int? count;
  final VoidCallback onTap;
  final VoidCallback? onToggle;
  final Key? toggleKey;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final fg = selected ? cs.onSecondaryContainer : cs.onSurface;
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 1),
      child: Material(
        color: dropping
            ? cs.primary.withValues(alpha: .16)
            : selected
            ? cs.secondaryContainer
            : Colors.transparent,
        borderRadius: BorderRadius.circular(7),
        child: InkWell(
          borderRadius: BorderRadius.circular(7),
          onTap: onTap,
          child: Container(
            height: 30,
            padding: EdgeInsets.only(left: 4 + depth * 16.0, right: 8),
            child: Row(
              children: [
                SizedBox(
                  width: 20,
                  child: onToggle != null && hasKids
                      ? InkWell(
                          key: toggleKey,
                          borderRadius: BorderRadius.circular(4),
                          onTap: onToggle,
                          child: Icon(
                            open ? Symbols.keyboard_arrow_down : Symbols.keyboard_arrow_right,
                            size: 18,
                            weight: 300,
                            color: cs.onSurfaceVariant,
                          ),
                        )
                      : null,
                ),
                Icon(icon, size: 18, weight: selected ? 400 : 300, fill: selected || onToggle != null ? 1 : 0, color: fg),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13, fontWeight: selected ? FontWeight.w500 : FontWeight.w400, color: fg),
                  ),
                ),
                if (count != null && count! > 0)
                  Text('$count', style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
