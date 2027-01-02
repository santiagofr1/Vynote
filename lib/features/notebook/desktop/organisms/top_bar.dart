import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';
import '../../../../shared/ui/atoms/glass_icon_button.dart';
import '../../../../shared/ui/atoms/glass_panel.dart';
import '../../../editor/page_editor/page_editor.dart';
import '../desk_actions.dart';
import '../molecules/notebook_menu_bar.dart';

/// Barra de arriba: volver y menús | nombre al medio | buscador, mostrar la columna y ajustes. En modo lectura, en
/// lugar de la columna quedan marcar, bloquear zoom, pantalla completa y salir.
class NotebookDeskTopBar extends StatelessWidget {
  const NotebookDeskTopBar({
    super.key,
    required this.actions,
    required this.title,
    required this.searchField,
    required this.reading,
    required this.onExitReading,
    this.onSettings,
  });
  final DeskActions actions;

  /// El `NotebookTitle` y el `NotebookSearchField` de siempre.
  final Widget title, searchField;
  final bool reading;
  final VoidCallback onExitReading;
  final VoidCallback? onSettings;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final a = actions;
    return GlassPanel(
      key: const Key('deskNotebookTopBar'),
      height: 52,
      padding: const EdgeInsets.symmetric(horizontal: 8),
      child: LayoutBuilder(
        builder: (context, box) {
          final search = (box.maxWidth * .21).clamp(150.0, 280.0);
          return Row(
            children: [
              Expanded(
                child: Row(
                  children: [
                    // flecha para volver a la biblioteca (también Archivo → Volver y Ctrl+W)
                    GlassIconButton(
                      key: const Key('back'),
                      icon: Symbols.arrow_back,
                      tooltip: '${l.deskBackToLibrary} (Ctrl+W)',
                      onPressed: a.leave,
                    ),
                    const SizedBox(width: 8),
                    Flexible(child: NotebookMenuBar(actions: a)),
                  ],
                ),
              ),
              ConstrainedBox(constraints: BoxConstraints(maxWidth: box.maxWidth * .3), child: title),
              Expanded(
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.end,
                  children: [
                    Flexible(child: SizedBox(width: search, height: 36, child: searchField)),
                    const SizedBox(width: 8),
                    if (reading) ...[
                      GlassIconButton(
                        key: const ValueKey('menu-bookmark'),
                        icon: Symbols.bookmark,
                        tooltip: a.hasDoc && a.bookmarked() ? l.menuMoreBookmarkRemove : l.menuMoreBookmarkAdd,
                        selected: a.hasDoc && a.bookmarked(),
                        onPressed: a.hasDoc ? a.bookmark : null,
                      ),
                      GlassIconButton(
                        key: const ValueKey('menu-zoomlock'),
                        icon: Symbols.lock,
                        tooltip: l.deskLockZoom,
                        selected: a.editor()?.tools.zoomLocked ?? false,
                        onPressed: a.editor()?.toggleZoomLock,
                      ),
                      GlassIconButton(
                        key: const ValueKey('menu-fullscreen'),
                        icon: Symbols.fullscreen,
                        tooltip: '${l.menuMoreFullscreen} (F11)',
                        onPressed: () => a.more('fullscreen'),
                      ),
                      TextButton.icon(
                        key: const Key('exitReading'),
                        onPressed: onExitReading,
                        icon: const Icon(Symbols.menu_book, weight: 300, size: 18),
                        label: Text(l.menuMoreReadingExit),
                      ),
                    ] else
                      GlassIconButton(
                        key: const Key('deskToggleSide'),
                        icon: Symbols.side_navigation,
                        tooltip: '${l.deskShortcutSidePanel} (Ctrl+\\)',
                        selected: a.sideOpen(),
                        onPressed: a.toggleSide,
                      ),
                    if (onSettings != null)
                      GlassIconButton(
                        key: const Key('deskSettings'),
                        icon: Symbols.settings,
                        tooltip: l.settingsTitle,
                        onPressed: onSettings,
                      ),
                  ],
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}
