import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/glass_style.dart';
import '../../../../l10n/l10n.dart';
import '../../../../shared/ui/atoms/glass_icon_button.dart';
import '../../../../shared/ui/atoms/glass_panel.dart';
import '../molecules/new_button.dart';
import '../molecules/search_field.dart';

/// Barra de arriba: la marca, el buscador al medio y, a la derecha, lista o portadas, Ajustes y "Nuevo".
class LibraryTopBar extends StatelessWidget {
  const LibraryTopBar({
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
    required this.onSettings,
  });
  final TextEditingController searchCtl;
  final FocusNode searchFocus;

  /// 'list' o 'grid'.
  final String view;
  final VoidCallback onNewNotebook, onNewFolder, onImport, onImportFolder, onClearQuery, onSettings;
  final ValueChanged<String> onQuery, onView;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    final l = context.l10n;
    return GlassPanel(
      key: const Key('deskLibTopBar'),
      height: 52,
      padding: const EdgeInsets.only(left: 18, right: 8),
      child: LayoutBuilder(
        builder: (context, box) => Row(
          children: [
            Expanded(
              child: Text('Vynote', style: TextStyle(fontSize: 16, fontWeight: FontWeight.w700, color: g.text)),
            ),
            SizedBox(
              width: (box.maxWidth * .36).clamp(160.0, 460.0),
              child: LibrarySearchField(
                controller: searchCtl,
                focus: searchFocus,
                onChanged: onQuery,
                onClear: onClearQuery,
              ),
            ),
            Expanded(
              child: Row(
                mainAxisAlignment: MainAxisAlignment.end,
                children: [
                  GlassIconButton(
                    key: const Key('deskLibViewList'),
                    icon: Symbols.view_list,
                    tooltip: l.deskLibViewList,
                    selected: view == 'list',
                    onPressed: () => onView('list'),
                  ),
                  GlassIconButton(
                    key: const Key('deskLibViewGrid'),
                    icon: Symbols.grid_view,
                    tooltip: l.deskLibViewGrid,
                    selected: view == 'grid',
                    onPressed: () => onView('grid'),
                  ),
                  const SizedBox(width: 4),
                  GlassIconButton(
                    key: const Key('deskLibMenu'),
                    icon: Symbols.settings,
                    tooltip: l.settingsTitle,
                    onPressed: onSettings,
                  ),
                  const SizedBox(width: 4),
                  NewButton(
                    onNotebook: onNewNotebook,
                    onFolder: onNewFolder,
                    onImport: onImport,
                    onImportFolder: onImportFolder,
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
