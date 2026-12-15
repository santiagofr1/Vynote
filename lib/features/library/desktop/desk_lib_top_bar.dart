import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/metrics.dart';
import '../../../l10n/l10n.dart';
import '../../notebook/desktop/desk_button.dart';

/// Barra de arriba de la biblioteca de escritorio (48 px): cuaderno nuevo, carpeta nueva e importar a la izquierda;
/// a la derecha el buscador, el selector Lista | Portadas y el menú ⋮ (sincronización y ajustes).
class DeskLibTopBar extends StatelessWidget {
  const DeskLibTopBar({
    super.key,
    required this.searchCtl,
    required this.searchFocus,
    required this.view,
    required this.onNewNotebook,
    required this.onNewFolder,
    required this.onImport,
    required this.onImportFolder,
    required this.onQuery,
    required this.onClearQuery,
    required this.onView,
    required this.onMenu,
  });
  final TextEditingController searchCtl;
  final FocusNode searchFocus;

  /// 'list' o 'grid'.
  final String view;
  final VoidCallback onNewNotebook, onNewFolder, onImport, onImportFolder, onClearQuery, onMenu;
  final ValueChanged<String> onQuery, onView;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l = context.l10n;
    return Container(
      key: const Key('deskLibTopBar'),
      height: 48,
      padding: const EdgeInsets.symmetric(horizontal: 10),
      decoration: BoxDecoration(
        color: cs.surfaceContainerLow,
        border: Border(bottom: BorderSide(color: cs.outlineVariant)),
      ),
      child: Row(
        children: [
          SizedBox(
            height: 32,
            child: FilledButton.icon(
              key: const Key('deskLibNewNotebook'),
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 12),
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(8)),
                textStyle: const TextStyle(fontSize: 13, fontWeight: FontWeight.w500),
              ),
              onPressed: onNewNotebook,
              icon: const Icon(Symbols.add, size: 20, weight: 400),
              label: Text(l.deskLibNewNotebook),
            ),
          ),
          const SizedBox(width: 6),
          DeskButton(
            key: const Key('deskLibNewFolder'),
            icon: Symbols.create_new_folder,
            label: l.deskLibNewFolder,
            tooltip: '${l.deskLibNewFolder} (Ctrl+Shift+N)',
            onPressed: onNewFolder,
          ),
          DeskButton(
            key: const Key('deskLibImport'),
            icon: Symbols.upload_file,
            label: l.deskLibImport,
            tooltip: l.libraryImportNotebook,
            onPressed: onImport,
          ),
          DeskButton(
            key: const Key('deskLibImportFolder'),
            icon: Symbols.folder_zip,
            label: l.deskLibImportFolder,
            tooltip: l.libraryImportFolder,
            onPressed: onImportFolder,
          ),
          const Spacer(),
          SizedBox(width: 320, height: 32, child: _search(context)),
          const SizedBox(width: 10),
          _ViewSwitch(view: view, onView: onView),
          const SizedBox(width: 4),
          IconButton(
            key: const Key('deskLibMenu'),
            tooltip: l.libraryMenuTooltip,
            visualDensity: VisualDensity.compact,
            onPressed: onMenu,
            icon: Icon(Symbols.more_vert, size: 20, weight: 300, color: cs.onSurfaceVariant),
          ),
        ],
      ),
    );
  }

  Widget _search(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l = context.l10n;
    return TextField(
      key: const Key('deskLibSearch'),
      controller: searchCtl,
      focusNode: searchFocus,
      onChanged: onQuery,
      style: const TextStyle(fontSize: 13),
      decoration: InputDecoration(
        hintText: l.deskLibSearchHint,
        hintStyle: TextStyle(fontSize: 13, color: cs.onSurfaceVariant),
        isDense: true,
        filled: true,
        fillColor: cs.surfaceContainerHighest,
        contentPadding: const EdgeInsets.symmetric(vertical: 8),
        prefixIcon: Icon(Symbols.search, size: 18, weight: 300, color: cs.onSurfaceVariant),
        prefixIconConstraints: const BoxConstraints(minWidth: 34),
        suffixIcon: ListenableBuilder(
          listenable: searchCtl,
          builder: (_, _) => searchCtl.text.isEmpty
              ? const SizedBox.shrink()
              : IconButton(
                  key: const Key('deskLibSearchClear'),
                  tooltip: l.librarySearchClear,
                  padding: EdgeInsets.zero,
                  constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
                  onPressed: onClearQuery,
                  icon: Icon(Symbols.close, size: 16, weight: 300, color: cs.onSurfaceVariant),
                ),
        ),
        suffixIconConstraints: const BoxConstraints(minWidth: 30),
        border: OutlineInputBorder(borderRadius: BorderRadius.circular(8), borderSide: BorderSide.none),
      ),
    );
  }
}

/// Selector de dos íconos (lista | portadas), segmentado como el Índice | Hojas del panel del cuaderno.
class _ViewSwitch extends StatelessWidget {
  const _ViewSwitch({required this.view, required this.onView});
  final String view;
  final ValueChanged<String> onView;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l = context.l10n;
    Widget seg(Key key, IconData icon, String tip, String value) {
      final on = view == value;
      return Tooltip(
        message: tip,
        waitDuration: kTooltipWait,
        child: GestureDetector(
          key: key,
          behavior: HitTestBehavior.opaque,
          onTap: () => onView(value),
          child: Container(
            width: 34,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: on ? cs.surface : Colors.transparent,
              borderRadius: BorderRadius.circular(6),
              boxShadow: on
                  ? [BoxShadow(color: Colors.black.withValues(alpha: .12), blurRadius: 3, offset: const Offset(0, 1))]
                  : null,
            ),
            child: Icon(icon, size: 18, weight: on ? 400 : 300, color: on ? cs.onSurface : cs.onSurfaceVariant),
          ),
        ),
      );
    }

    return Container(
      height: 28,
      padding: const EdgeInsets.all(2),
      decoration: BoxDecoration(color: cs.surfaceContainerHighest, borderRadius: BorderRadius.circular(8)),
      child: Row(
        children: [
          seg(const Key('deskLibViewList'), Symbols.view_list, l.deskLibViewList, 'list'),
          seg(const Key('deskLibViewGrid'), Symbols.grid_view, l.deskLibViewGrid, 'grid'),
        ],
      ),
    );
  }
}
