import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/domain.dart';
import '../../core/theme/metrics.dart';
import '../../l10n/l10n.dart';
import '../../shared/widgets/sync_indicator.dart';
import '../../sync/sync_controller.dart';
import 'library_drag.dart';

/// Arriba de la biblioteca: título (o carpeta abierta), sincronización, menú, migas de pan y búsqueda.
class LibraryHeader extends StatelessWidget {
  const LibraryHeader({
    super.key,
    required this.index,
    required this.current,
    required this.searching,
    required this.query,
    required this.searchCtl,
    required this.sync,
    required this.onOpenSync,
    required this.onMenu,
    required this.onGoTo,
    required this.onQuery,
    required this.onClearQuery,
    required this.onDrop,
  });
  final NotesIndex index;

  /// Carpeta abierta (null = inicio).
  final String? current;
  final bool searching;
  final String query;
  final TextEditingController searchCtl;
  final SyncController sync;
  final VoidCallback onOpenSync, onMenu, onClearQuery;
  final void Function(String? folder) onGoTo;
  final ValueChanged<String> onQuery;

  /// Soltaron algo sobre una miga de pan ([target]; null = Inicio).
  final void Function(LibraryDrag d, String? target) onDrop;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l = context.l10n;
    final idx = index;
    final folder = idx.folderById(current);
    final n = idx.notebooksIn(current).length, nf = idx.childrenOf(current).length;
    final parts = [if (n > 0 || nf == 0) l.libraryNotebookCount(n), if (nf > 0) l.libraryFolderCount(nf)];
    final sub = idx.notebooks.isEmpty && idx.folders.isEmpty
        ? l.libraryHeaderFirst
        : l.libraryHeaderHint(parts.join(' · '));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (folder != null)
              IconButton(
                key: const Key('up'),
                tooltip: l.libraryUpTooltip,
                icon: const Icon(Symbols.arrow_back, weight: 400),
                onPressed: () => onGoTo(folder.parent),
              ),
            Expanded(
              child: Text(
                folder?.name ?? l.libraryTitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.headlineMedium
                    ?.copyWith(fontWeight: FontWeight.w500, color: cs.onSurface),
              ),
            ),
            SyncIndicator(sync: sync, onTap: onOpenSync),
            IconButton(
              key: const Key('libraryMenu'),
              tooltip: l.libraryMenuTooltip,
              icon: const Icon(Symbols.more_vert, weight: 400),
              onPressed: onMenu,
            ),
          ],
        ),
        if (folder != null) _Breadcrumb(index: idx, current: current, onGoTo: onGoTo, onDrop: onDrop),
        const SizedBox(height: 4),
        Text(searching ? l.libraryResultsEverywhere : sub, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 14)),
        const SizedBox(height: 14),
        TextField(
          key: const Key('librarySearch'),
          controller: searchCtl,
          onChanged: onQuery,
          textInputAction: TextInputAction.search,
          decoration: InputDecoration(
            hintText: l.librarySearchHint,
            prefixIcon: const Icon(Symbols.search, weight: 300),
            suffixIcon: query.isEmpty
                ? null
                : IconButton(
                    key: const Key('librarySearchClear'),
                    tooltip: l.librarySearchClear,
                    icon: const Icon(Symbols.close, weight: 300),
                    onPressed: onClearQuery,
                  ),
            filled: true,
            fillColor: cs.surfaceContainerHigh,
            isDense: true,
            border: OutlineInputBorder(borderRadius: BorderRadius.circular(28), borderSide: BorderSide.none),
          ),
        ),
      ],
    );
  }
}

/// Inicio › Facultad › Análisis (cada tramo lleva a esa carpeta, menos el último)
class _Breadcrumb extends StatelessWidget {
  const _Breadcrumb({required this.index, required this.current, required this.onGoTo, required this.onDrop});
  final NotesIndex index;
  final String? current;
  final void Function(String? folder) onGoTo;
  final void Function(LibraryDrag d, String? target) onDrop;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final path = index.pathOf(current);
    Widget crumb(String key, String name, String? id, {bool last = false}) => DropZone(
      accepts: (d) => d.canDropOn(index, id),
      onDrop: (d) => onDrop(d, id),
      builder: (_, hovering) => AnimatedContainer(
        duration: kFastAnim,
        decoration: BoxDecoration(
          color: hovering ? cs.primary.withValues(alpha: .18) : null,
          borderRadius: BorderRadius.circular(8),
          border: hovering ? Border.all(color: cs.primary, width: 1.5) : null,
        ),
        child: InkWell(
          key: Key(key),
          borderRadius: BorderRadius.circular(6),
          onTap: last ? null : () => onGoTo(id),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 2),
            child: Text(
              name,
              style: TextStyle(
                fontSize: 14,
                fontWeight: last ? FontWeight.w600 : FontWeight.w400,
                color: last ? cs.onSurface : cs.primary,
              ),
            ),
          ),
        ),
      ),
    );
    return Padding(
      padding: const EdgeInsets.only(top: 2),
      child: Wrap(
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          crumb('crumb-inicio', context.l10n.libraryHome, null),
          for (final f in path) ...[
            Icon(Symbols.chevron_right, size: 16, color: cs.onSurfaceVariant),
            crumb('crumb-${f.name}', f.name, f.id, last: f == path.last),
          ],
        ],
      ),
    );
  }
}
