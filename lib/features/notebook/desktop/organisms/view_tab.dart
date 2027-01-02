import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';
import '../../../editor/page_editor/page_editor.dart';
import '../atoms/panel_row.dart';
import '../atoms/panel_section.dart';
import '../desk_actions.dart';
import '../molecules/zoom_control.dart';

/// Pestaña Vista: columna y búsqueda, la hoja (estilo, marcador, secciones), pantalla y zoom.
class ViewTab extends StatelessWidget {
  const ViewTab({super.key, required this.a});
  final DeskActions a;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ed = a.editor();
    final bookmarked = a.hasDoc && a.bookmarked();
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        PanelSection(
          title: l.deskHeadShow,
          line: false,
          child: Column(
            children: [
              PanelRow(
                key: const ValueKey('menu-side'),
                icon: Symbols.side_navigation,
                label: l.deskSidePanel,
                checked: a.sideOpen(),
                onTap: a.toggleSide,
              ),
              PanelRow(
                key: const ValueKey('menu-find'),
                icon: Symbols.search,
                label: l.commonSearch,
                shortcut: 'Ctrl+F',
                divider: false,
                onTap: a.find,
              ),
            ],
          ),
        ),
        PanelSection(
          title: l.deskHeadSheet,
          child: Column(
            children: [
              PanelRow(
                key: const ValueKey('ribbon-style'),
                icon: Symbols.palette,
                label: a.nb.canvas ? l.menuMorePaperColor : l.menuMoreStyle,
                onTap: a.hasDoc ? () => a.more('style') : null,
              ),
              PanelRow(
                key: const ValueKey('menu-bookmark'),
                icon: Symbols.bookmark,
                fill: bookmarked,
                label: bookmarked ? l.menuMoreBookmarkRemove : l.menuMoreBookmarkAdd,
                onTap: a.hasDoc ? a.bookmark : null,
              ),
              Builder(
                builder: (c) => PanelRow(
                  key: const ValueKey('ribbon-sections'),
                  icon: Symbols.layers,
                  label: l.deskSections,
                  divider: false,
                  onTap: a.hasDoc
                      ? () {
                          final b = c.findRenderObject() as RenderBox;
                          a.sections(b.localToGlobal(Offset.zero) & b.size);
                        }
                      : null,
                ),
              ),
            ],
          ),
        ),
        PanelSection(
          title: l.deskHeadScreen,
          child: Column(
            children: [
              PanelRow(
                key: const ValueKey('menu-reading'),
                icon: Symbols.menu_book,
                label: l.menuMoreReading,
                shortcut: 'Esc',
                onTap: () => a.more('reading'),
              ),
              PanelRow(
                key: const ValueKey('menu-fullscreen'),
                icon: Symbols.fullscreen,
                label: l.menuMoreFullscreen,
                shortcut: 'F11',
                divider: false,
                onTap: () => a.more('fullscreen'),
              ),
            ],
          ),
        ),
        if (ed != null)
          PanelSection(
            title: l.deskHeadZoom,
            child: Column(
              children: [
                Center(child: ZoomControl(ed: ed)),
                ListenableBuilder(
                  listenable: ed.chrome,
                  builder: (_, _) => PanelRow(
                    key: const ValueKey('menu-zoomlock'),
                    icon: Symbols.lock,
                    label: l.deskLockZoom,
                    checked: ed.tools.zoomLocked,
                    divider: false,
                    onTap: ed.toggleZoomLock,
                  ),
                ),
              ],
            ),
          ),
      ],
    );
  }
}
