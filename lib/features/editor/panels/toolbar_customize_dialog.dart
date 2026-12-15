import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../../l10n/l10n.dart';
import 'toolbar.dart';

/// Diálogo para ordenar y esconder los elementos de la barra (#72): las herramientas y los bloques de colores y de deshacer. Devuelve true si se cambió algo.
/// Trabaja sobre copias: recién al tocar "Listo" se aplican a [ts].
Future<bool> showToolbarCustomizeDialog(BuildContext context, ToolState ts) async {
  var order = List<String>.of(ts.barOrder);
  var hidden = Set<String>.of(ts.barHidden);
  final before = (List<String>.of(order), Set<String>.of(hidden));
  final done = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) {
        final l = ctx.l10n;
        final cs = Theme.of(ctx).colorScheme;
        final visibles = order.where((id) => ToolState.barTool(id) != null && !hidden.contains(id)).length;
        return AlertDialog(
          key: const Key('toolbarCustomize'),
          title: Text(l.toolbarCustomizeTitle),
          content: SizedBox(
            width: 360,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l.toolbarCustomizeHint, style: Theme.of(ctx).textTheme.bodySmall?.copyWith(color: cs.onSurfaceVariant)),
                const SizedBox(height: 8),
                Flexible(
                  child: ReorderableListView(
                    shrinkWrap: true,
                    buildDefaultDragHandles: false,
                    // onReorderItem ya corrige newIndex por el elemento que se saca de oldIndex
                    onReorderItem: (oldIndex, newIndex) => setS(() {
                      order.insert(newIndex, order.removeAt(oldIndex));
                    }),
                    children: [
                      for (final (i, id) in order.indexed)
                        ListTile(
                          key: ValueKey('barRow-$id'),
                          // compactas: así entran en la tablet horizontal sin tener que desplazar mucho
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          contentPadding: const EdgeInsets.only(left: 0, right: 8),
                          leading: ReorderableDragStartListener(
                            index: i,
                            child: const Padding(padding: EdgeInsets.all(8), child: Icon(Symbols.drag_indicator, weight: 300)),
                          ),
                          title: _rowTitle(ctx, id),
                          trailing: Switch(
                            key: ValueKey('barShow-$id'),
                            value: !hidden.contains(id),
                            // la última herramienta visible no se puede apagar; los bloques sí
                            onChanged: visibles == 1 && ToolState.barTool(id) != null && !hidden.contains(id)
                                ? null
                                : (v) => setS(() => v ? hidden.remove(id) : hidden.add(id)),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(
              key: const Key('toolbarCustomizeReset'),
              onPressed: () => setS(() {
                order = List.of(ToolState.kBarItems);
                hidden = {};
              }),
              child: Text(l.toolbarCustomizeReset),
            ),
            FilledButton(
              key: const Key('toolbarCustomizeDone'),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(l.commonDone),
            ),
          ],
        );
      },
    ),
  );
  if (done != true) return false;
  ts.barOrder = order;
  ts.barHidden = hidden;
  return !_same(before.$1, order) || before.$2.length != hidden.length || !hidden.containsAll(before.$2);
}

/// Ícono y nombre de una fila: una herramienta o un bloque de la barra.
Widget _rowTitle(BuildContext ctx, String id) {
  final l = ctx.l10n;
  final tool = ToolState.barTool(id);
  final (icon, label, hint) = tool != null
      ? (toolLook(ctx, tool).icon, toolLook(ctx, tool).label, null)
      : id == ToolState.kBarColors
      ? (Symbols.palette, l.toolbarBlockColors, null)
      : (Symbols.undo, l.toolbarBlockHistory, l.toolbarBlockHistoryHint);
  return Row(
    children: [
      Icon(icon, size: 22, weight: 300),
      const SizedBox(width: 12),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(label),
            if (hint != null)
              Text(
                hint,
                style: Theme.of(ctx).textTheme.bodySmall?.copyWith(color: Theme.of(ctx).colorScheme.onSurfaceVariant),
              ),
          ],
        ),
      ),
    ],
  );
}

bool _same(List<String> a, List<String> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
