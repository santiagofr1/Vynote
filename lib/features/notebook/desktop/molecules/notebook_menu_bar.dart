import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/glass_style.dart';
import '../../../../l10n/l10n.dart';
import '../desk_actions.dart';

/// Menús Archivo y Ayuda del cuaderno de escritorio (lo demás está en el panel de herramientas).
/// El atajo de cada ítem solo se muestra a la derecha: los atajos de verdad los maneja la pantalla del cuaderno
/// (si el ítem registrara el suyo, el atajo se ejecutaría dos veces).
class NotebookMenuBar extends StatelessWidget {
  const NotebookMenuBar({super.key, required this.actions});
  final DeskActions actions;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    final l = context.l10n;
    final a = actions, nb = a.nb;
    final button = ButtonStyle(
      minimumSize: const WidgetStatePropertyAll(Size(0, 32)),
      padding: const WidgetStatePropertyAll(EdgeInsets.symmetric(horizontal: 10)),
      shape: WidgetStatePropertyAll(RoundedRectangleBorder(borderRadius: BorderRadius.circular(kGlassControlRadius))),
      textStyle: const WidgetStatePropertyAll(TextStyle(fontSize: 13)),
      foregroundColor: WidgetStatePropertyAll(g.text),
    );

    /// Ítem con el atajo a la derecha.
    Widget item(String id, String label, VoidCallback onTap, {String? keys}) => MenuItemButton(
      key: ValueKey('menu-$id'),
      onPressed: onTap,
      style: button,
      child: SizedBox(
        width: 240,
        child: Row(
          children: [
            Expanded(child: Text(label)),
            if (keys != null) Text(keys, style: TextStyle(fontSize: 12, color: g.muted)),
          ],
        ),
      ),
    );
    Widget sub(String id, String label, List<Widget> items) =>
        SubmenuButton(key: ValueKey('menu-$id'), style: button, menuChildren: items, child: Text(label));
    const sep = Divider(height: 9, thickness: 1);
    return MenuBar(
      style: const MenuStyle(
        backgroundColor: WidgetStatePropertyAll(Colors.transparent),
        elevation: WidgetStatePropertyAll(0),
        padding: WidgetStatePropertyAll(EdgeInsets.zero),
        side: WidgetStatePropertyAll(BorderSide.none),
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
        sub('help', l.deskMenuHelp, [item('shortcuts', l.menuMoreShortcuts, a.shortcuts, keys: 'Ctrl+/')]),
      ],
    );
  }
}
