import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/domain/domain.dart';
import '../../../l10n/l10n.dart';
import '../../editor/page_editor/page_editor.dart';
import '../../editor/panels/format_controls.dart';
import 'desk_actions.dart';
import 'desk_button.dart';
import '../../../shared/widgets/ribbon_groups.dart';
import 'desk_color_strip.dart';

/// Las pestañas de la cinta, en orden (el nombre en inglés va en las keys: `ribbon-tab-<name>`).
enum RibbonTab { home, draw, insert, page, view }

/// Contenido de una pestaña de la cinta. [ed] es null mientras no hay editor: todo queda deshabilitado.
class DeskRibbonContent extends StatelessWidget {
  const DeskRibbonContent({super.key, required this.tab, required this.ed, required this.a});
  final RibbonTab tab;
  final PageEditorState? ed;
  final DeskActions a;

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final ts = ed?.tools;
    DeskButton tool(Tool t, IconData icon, String name, {String? key, bool text = false}) => DeskButton(
      key: ValueKey('ribbon-${t.name}'),
      icon: icon,
      tooltip: key == null ? name : '$name ($key)',
      label: text ? name : null,
      selected: ts?.tool == t,
      onPressed: ed == null ? null : () => ed!.tapTool(t),
    );
    DeskButton ins(String v, IconData icon, String name) => DeskButton(
      key: ValueKey('ribbon-insert-$v'),
      icon: icon,
      tooltip: name,
      label: name,
      onPressed: a.hasDoc ? () => a.insert(v) : null,
    );
    final strip = ts == null
        ? const SizedBox.shrink()
        : DeskColorStrip(
            ts: ts,
            maxFavorites: tab == RibbonTab.draw ? 8 : 5,
            showWidth: tab == RibbonTab.draw,
            onFavorite: ed!.useFavorite,
            onOpenPanel: ed!.openToolPanel,
          );
    // escribiendo, el formato ocupa lugar: las herramientas van solo con el ícono (el nombre queda en el tooltip)
    final typing = ed?.textFields.focused != null;
    final children = switch (tab) {
      RibbonTab.home => [
        DeskButton(
          icon: Symbols.undo,
          tooltip: '${l.toolUndo} (Ctrl+Z)',
          onPressed: ed != null && ed!.canUndo ? ed!.undo : null,
        ),
        DeskButton(
          icon: Symbols.redo,
          tooltip: '${l.toolRedo} (Ctrl+Y)',
          onPressed: ed != null && ed!.canRedo ? ed!.redo : null,
        ),
        DeskButton(
          icon: Symbols.content_paste,
          tooltip: '${l.deskPaste} (Ctrl+V)',
          onPressed: ed == null ? null : () => ed!.pasteFromKeyboard(),
        ),
        const DeskDivider(),
        tool(Tool.select, Symbols.highlight_alt, l.deskToolSelect, key: 'S'),
        tool(Tool.pen, Symbols.stylus, l.deskToolPen, key: 'P', text: !typing),
        tool(Tool.hl, Symbols.ink_highlighter, l.deskToolHighlighter, key: 'H'),
        tool(Tool.eraser, Symbols.ink_eraser, l.deskToolEraser, key: 'E'),
        tool(Tool.text, Symbols.keyboard, l.deskToolText, key: 'T', text: !typing),
        // el título del índice con las herramientas: siempre a mano, también mientras se escribe (#64)
        tool(Tool.title, Symbols.format_list_numbered, l.deskToolTitle, text: !typing),
        const DeskDivider(),
        // con un bloque de texto con foco, el formato; si no, los colores
        if (typing) FormatControls(fields: ed!.textFields) else strip,
      ],
      RibbonTab.draw => [
        tool(Tool.select, Symbols.highlight_alt, l.deskToolSelect, key: 'S', text: true),
        tool(Tool.pen, Symbols.stylus, l.deskToolPen, key: 'P', text: true),
        tool(Tool.hl, Symbols.ink_highlighter, l.deskToolHighlighter, key: 'H', text: true),
        tool(Tool.eraser, Symbols.ink_eraser, l.deskToolEraser, key: 'E', text: true),
        tool(Tool.paint, Symbols.brush, l.deskToolPaint, text: true),
        tool(Tool.shape, Symbols.shapes, l.deskToolShapes, key: 'F', text: true),
        tool(Tool.laser, Symbols.stylus_laser_pointer, l.deskToolLaser, key: 'L', text: true),
        const DeskDivider(),
        strip,
      ],
      RibbonTab.insert => [
        if (!a.nb.canvas) ins('sheet', Symbols.note_add, l.menuInsertSheet),
        DeskButton(
          key: const ValueKey('ribbon-template'),
          icon: Symbols.palette,
          tooltip: l.deskTemplate,
          label: l.deskTemplate,
          onPressed: a.hasDoc ? () => a.more('style') : null,
        ),
        const DeskDivider(),
        ins('pdf', Symbols.picture_as_pdf, l.menuInsertPdf),
        ins('image', Symbols.image, l.menuInsertImage),
        ins('audio', Symbols.music_note, l.menuInsertAudio),
        ins('sticky', Symbols.sticky_note_2, l.menuInsertSticky),
        ins('voice', Symbols.mic, l.deskInsertVoice),
      ],
      RibbonTab.page => [
        DeskButton(
          key: const ValueKey('ribbon-style'),
          icon: Symbols.palette,
          tooltip: a.nb.canvas ? l.deskPaperColor : l.deskStyle,
          label: a.nb.canvas ? l.menuMorePaperColor : l.menuMoreStyle,
          onPressed: a.hasDoc ? () => a.more('style') : null,
        ),
        DeskButton(
          key: const ValueKey('ribbon-bookmark'),
          icon: Symbols.bookmark,
          tooltip: a.bookmarked() ? l.menuMoreBookmarkRemove : l.menuMoreBookmarkAdd,
          label: a.bookmarked() ? l.menuMoreBookmarkRemove : l.menuMoreBookmarkAdd,
          selected: a.bookmarked(),
          fill: a.bookmarked(),
          onPressed: a.hasDoc ? a.bookmark : null,
        ),
        Builder(
          builder: (c) => DeskButton(
            key: const ValueKey('ribbon-sections'),
            icon: Symbols.layers,
            tooltip: l.deskSections,
            label: l.deskSections,
            onPressed: a.hasDoc
                ? () {
                    final b = c.findRenderObject() as RenderBox;
                    a.sections(b.localToGlobal(Offset.zero) & b.size);
                  }
                : null,
          ),
        ),
      ],
      RibbonTab.view => [
        DeskButton(
          key: const ValueKey('ribbon-reading'),
          icon: Symbols.menu_book,
          tooltip: l.menuMoreReading,
          label: l.menuMoreReading,
          onPressed: a.hasDoc ? () => a.more('reading') : null,
        ),
        DeskButton(
          key: const ValueKey('ribbon-fullscreen'),
          icon: Symbols.open_in_full,
          tooltip: '${l.menuMoreFullscreen} (F11)',
          label: l.menuMoreFullscreen,
          onPressed: () => a.more('fullscreen'),
        ),
        const DeskDivider(),
        DeskButton(
          key: const ValueKey('ribbon-side'),
          icon: Symbols.side_navigation,
          tooltip: '${l.deskSidePanel} (Ctrl+\\)',
          label: l.deskSidePanel,
          selected: a.sideOpen(),
          onPressed: a.toggleSide,
        ),
        DeskButton(
          key: const ValueKey('ribbon-zoomlock'),
          icon: ts?.zoomLocked == true ? Symbols.lock : Symbols.lock_open,
          tooltip: l.deskLockZoom,
          label: l.deskLockZoom,
          selected: ts?.zoomLocked == true,
          onPressed: ed?.toggleZoomLock,
        ),
      ],
    };
    return RibbonGroups(children: children);
  }
}
