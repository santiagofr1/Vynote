import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../l10n/l10n.dart';
import '../../../../shared/widgets/menu_row.dart';
import '../../pages_panel.dart' show SheetAction;

/// Menú de la hoja [k] (de [count]) en [at] (global).
Future<SheetAction?> showSheetContextMenu(BuildContext context, Offset at, {required int k, required int count}) {
  final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
  final l = context.l10n;
  PopupMenuItem<SheetAction> item(SheetAction a, IconData icon, String name, {bool danger = false}) => PopupMenuItem(
    key: Key('sheetAction-${a.name}'),
    value: a,
    child: MenuRow(icon, name, danger: danger),
  );
  return showMenu<SheetAction>(
    context: context,
    position: RelativeRect.fromRect(overlay.globalToLocal(at) & Size.zero, Offset.zero & overlay.size),
    items: [
      item(SheetAction.rename, Symbols.edit, l.commonRename),
      item(SheetAction.addAfter, Symbols.note_add, l.pagesNewAfterMenu),
      item(SheetAction.addWithTemplate, Symbols.note_stack_add, l.pagesNewWithTemplate),
      item(SheetAction.duplicate, Symbols.content_copy, l.pagesDuplicate),
      item(SheetAction.saveTemplate, Symbols.bookmark_add, l.pagesSaveTemplate),
      if (k > 0) item(SheetAction.moveUp, Symbols.arrow_upward, l.pagesMoveBefore),
      if (k < count - 1) item(SheetAction.moveDown, Symbols.arrow_downward, l.pagesMoveAfter),
      if (count > 1) item(SheetAction.delete, Symbols.delete, l.commonDelete, danger: true),
    ],
  );
}
