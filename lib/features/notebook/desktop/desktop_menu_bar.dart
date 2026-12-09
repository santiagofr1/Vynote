import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../l10n/l10n.dart';
import '../../editor/page_editor/page_editor.dart';
import 'desk_actions.dart';

/// Barra de menús del cuaderno de escritorio: Archivo, Editar, Ver, Insertar, Página y Ayuda.
/// El atajo de cada ítem solo se muestra a la derecha: los atajos de verdad los maneja la pantalla del cuaderno
/// (si el ítem registrara el suyo, el atajo se ejecutaría dos veces).
class DesktopMenuBar extends StatelessWidget {
  const DesktopMenuBar({super.key, required this.actions, required this.reading});
  final DeskActions actions;
  final bool reading;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final l = context.l10n;
    final a = actions, nb = a.nb, ed = a.editor();
    final edit = !reading; // en modo lectura lo que edita queda deshabilitado
    final bookmarked = a.hasDoc && a.bookmarked();
    final button = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 32)),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10)),
      shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(6))),
      textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 13)),
    );

    /// Ítem con el atajo a la derecha y, si [checked] no es null, una marca a la izquierda.
    Widget item(String id, String label, VoidCallback? onTap, {String? keys, bool? checked}) => MenuItemButton(
      key: ValueKey('menu-$id'),
      onPressed: onTap,
      style: button,
      leadingIcon: SizedBox(
        width: 18,
        child: checked == true ? Icon(Symbols.check, size: 18, weight: 400, color: cs.primary) : null,
      ),
      child: SizedBox(
        width: 230,
        child: Row(
          children: [
            Expanded(child: Text(label)),
            if (keys != null) Text(keys, style: TextStyle(fontSize: 12, color: cs.onSurfaceVariant)),
          ],
        ),
      ),
    );
    Widget sub(String id, String label, List<Widget> items) => SubmenuButton(
      key: ValueKey('menu-$id'),
      style: button,
      menuStyle: MenuStyle(
        backgroundColor: WidgetStatePropertyAll(cs.surfaceContainerHigh),
        shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(10))),
      ),
      menuChildren: items,
      child: Text(label),
    );
    const sep = Divider(height: 9, thickness: 1);
    return MenuBar(
      style: const MenuStyle(
        backgroundColor: WidgetStatePropertyAll(Colors.transparent),
        elevation: WidgetStatePropertyAll(0),
        padding: WidgetStatePropertyAll(EdgeInsets.zero),
      ),
      children: [
        sub('file', l.deskMenuFile, [
          item('leave', l.deskBackToLibrary, a.leave, keys: 'Ctrl+W'),
          sep,
          item('export', l.deskExport, () => a.more('export')),
          item('print', l.deskPrint, () => a.more('print'), keys: 'Ctrl+P'),
          item('share', l.menuMoreShare, () => a.more('share')),
          sep,
          item('rename', l.deskRename, () => a.more('rename')),
          item('fav', nb.favorite ? l.menuMoreFavoriteRemove : l.menuMoreFavoriteAdd, () => a.more('fav')),
          item('lock', nb.pin != null ? l.menuMoreLockRemove : l.menuMoreLockAdd, () => a.more('lock')),
          sep,
          item('delete', l.deskDeleteNotebook, () => a.more('delete')),
        ]),
        sub('edit', l.deskMenuEdit, [
          item('undo', l.toolUndo, edit && ed != null && ed.canUndo ? ed.undo : null, keys: 'Ctrl+Z'),
          item('redo', l.toolRedo, edit && ed != null && ed.canRedo ? ed.redo : null, keys: 'Ctrl+Y'),
          sep,
          item('paste', l.deskPaste, edit ? ed?.pasteFromKeyboard : null, keys: 'Ctrl+V'),
          sep,
          item('find', l.commonSearch, a.find, keys: 'Ctrl+F'),
        ]),
        sub('view', l.deskMenuView, [
          item('side', l.deskSidePanel, a.toggleSide, keys: 'Ctrl+\\', checked: a.sideOpen()),
          item('reading', l.menuMoreReading, () => a.more('reading'), checked: reading),
          item('fullscreen', l.menuMoreFullscreen, () => a.more('fullscreen'), keys: 'F11'),
          sep,
          item('zoomlock', l.deskLockZoom, ed?.toggleZoomLock, checked: ed?.tools.zoomLocked == true),
        ]),
        sub('insert', l.deskMenuInsert, [
          if (!nb.canvas) item('insert-sheet', l.menuInsertSheet, edit ? () => a.insert('sheet') : null),
          if (!nb.canvas) sep,
          item('insert-pdf', l.deskInsertPdf, edit ? () => a.insert('pdf') : null),
          item('insert-image', l.deskInsertImage, edit ? () => a.insert('image') : null),
          item('insert-audio', l.deskInsertAudio, edit ? () => a.insert('audio') : null),
          item('insert-sticky', l.menuInsertSticky, edit ? () => a.insert('sticky') : null),
          item('insert-voice', l.deskInsertVoice, edit ? () => a.insert('voice') : null),
        ]),
        sub('page', l.deskMenuPage, [
          item('style', nb.canvas ? l.deskPaperColor : l.deskStyle, edit ? () => a.more('style') : null),
          item('bookmark', bookmarked ? l.menuMoreBookmarkRemove : l.menuMoreBookmarkAdd, a.hasDoc ? a.bookmark : null),
          sep,
          item('newSection', l.deskNewSection, edit ? a.newSection : null),
        ]),
        sub('help', l.deskMenuHelp, [item('shortcuts', l.menuMoreShortcuts, a.shortcuts, keys: 'Ctrl+/')]),
      ],
    );
  }
}
