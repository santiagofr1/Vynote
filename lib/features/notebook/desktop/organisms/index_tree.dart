import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';
import '../../../../core/theme/glass_style.dart';
import '../../../../l10n/l10n.dart';
import '../../../../shared/widgets/menu_row.dart';
import '../../../editor/page_editor/page_editor.dart';
import '../../index_panel.dart' show IndexAction;
import '../atoms/side_note.dart';
import '../molecules/index_row.dart';

/// El índice como árbol desplegable por niveles, por sección. Resalta el título que se está leyendo.
class IndexTree extends StatefulWidget {
  const IndexTree({
    super.key,
    required this.nb,
    required this.refresh,
    required this.editor,
    required this.collapsed,
    required this.onOpen,
    required this.onAction,
  });
  final Notebook nb;
  final Listenable refresh; // cambian los títulos, las hojas o la sección abierta
  final PageEditorState? Function() editor;

  /// Ids de los títulos plegados (lo guarda quien lo contiene, así sobrevive a cambiar de pestaña).
  final Set<String> collapsed;
  final ValueChanged<OutlineEntry> onOpen;
  final void Function(OutlineEntry entry, IndexAction action) onAction;

  @override
  State<IndexTree> createState() => _IndexTreeState();
}

class _IndexTreeState extends State<IndexTree> {
  Future<void> _menu(Offset at, OutlineEntry e) async {
    final overlay = Overlay.of(context).context.findRenderObject() as RenderBox;
    final l = context.l10n;
    PopupMenuItem<IndexAction> item(IndexAction a, IconData i, String t, {bool on = true, bool danger = false}) =>
        PopupMenuItem(key: Key('indexAction-${a.name}'), value: a, enabled: on, child: MenuRow(i, t, danger: danger));
    final v = await showMenu<IndexAction>(
      context: context,
      position: RelativeRect.fromRect(overlay.globalToLocal(at) & Size.zero, Offset.zero & overlay.size),
      items: [
        item(IndexAction.rename, Symbols.edit, l.commonRename),
        item(IndexAction.levelUp, Symbols.format_indent_decrease, l.indexLevelUp(e.level - 1), on: e.level > 1),
        item(IndexAction.levelDown, Symbols.format_indent_increase, l.indexLevelDown(e.level + 1), on: e.level < 9),
        const PopupMenuDivider(),
        item(IndexAction.remove, Symbols.delete, l.indexRemove, danger: true),
      ],
    );
    if (v != null && mounted) widget.onAction(e, v);
  }

  /// El último título de la sección abierta que quedó por encima de la línea de lectura.
  String? _reading(List<OutlineEntry> all) {
    final y = widget.editor()?.readingY;
    if (y == null) return null;
    String? id;
    for (final e in all) {
      if (e.sectionId == widget.nb.activeSection.id && e.sheet * kSheetStep + e.y <= y) id = e.headingId;
    }
    return id;
  }

  @override
  Widget build(BuildContext context) {
    final ed = widget.editor();
    return ListenableBuilder(
      listenable: Listenable.merge([widget.refresh, ?ed?.scrollChanges]),
      builder: (context, _) {
        final all = buildOutline(widget.nb);
        if (all.isEmpty) {
          return Align(alignment: Alignment.topCenter, child: SideNote(context.l10n.indexEmpty));
        }
        return ListView(padding: const EdgeInsets.only(bottom: 12), children: _rows(context, all));
      },
    );
  }

  List<Widget> _rows(BuildContext context, List<OutlineEntry> all) {
    final g = GlassStyle.from(context);
    final several = widget.nb.sections.length > 1;
    final current = _reading(all);
    final rows = <Widget>[];
    for (final s in widget.nb.sections) {
      final mine = [
        for (final e in all)
          if (e.sectionId == s.id) e,
      ];
      if (mine.isEmpty) continue;
      if (several) {
        rows.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 4),
            child: Text(
              s.name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: g.muted),
            ),
          ),
        );
      }
      var hidden = 99; // nivel desde el que está plegado
      for (final (i, e) in mine.indexed) {
        if (e.level > hidden) continue;
        final closed = widget.collapsed.contains(e.headingId);
        hidden = closed ? e.level : 99;
        final parent = i + 1 < mine.length && mine[i + 1].level > e.level;
        rows.add(
          IndexRow(
            key: Key('indexEntry-${e.headingId}'),
            entry: e,
            current: e.headingId == current,
            open: parent ? !closed : null,
            toggleKey: Key('indexToggle-${e.headingId}'),
            onToggle: () => setState(() {
              if (!widget.collapsed.remove(e.headingId)) widget.collapsed.add(e.headingId);
            }),
            onOpen: () => widget.onOpen(e),
            onMenu: (at) => _menu(at, e),
          ),
        );
      }
    }
    return rows;
  }
}
