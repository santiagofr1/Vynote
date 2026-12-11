import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../../core/domain/domain.dart';
import '../../../l10n/l10n.dart';
import 'toolbar.dart';

/// Diálogo para ordenar y esconder las herramientas de la barra (#72). Devuelve true si se cambió algo.
/// Trabaja sobre copias: recién al tocar "Listo" se aplican a [ts].
Future<bool> showToolbarCustomizeDialog(BuildContext context, ToolState ts) async {
  var order = List<Tool>.of(ts.barOrder);
  var hidden = Set<Tool>.of(ts.barHidden);
  final before = (List<Tool>.of(order), Set<Tool>.of(hidden));
  final done = await showDialog<bool>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, setS) {
        final l = ctx.l10n;
        final cs = Theme.of(ctx).colorScheme;
        final visibles = order.where((t) => !hidden.contains(t)).length;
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
                    onReorder: (oldIndex, newIndex) => setS(() {
                      if (newIndex > oldIndex) newIndex--;
                      order.insert(newIndex, order.removeAt(oldIndex));
                    }),
                    children: [
                      for (final (i, t) in order.indexed)
                        ListTile(
                          key: ValueKey('barRow-${t.name}'),
                          // compactas: así entran las 8 en la tablet horizontal sin tener que desplazar
                          dense: true,
                          visualDensity: VisualDensity.compact,
                          contentPadding: const EdgeInsets.only(left: 0, right: 8),
                          leading: ReorderableDragStartListener(
                            index: i,
                            child: const Padding(padding: EdgeInsets.all(8), child: Icon(Symbols.drag_indicator, weight: 300)),
                          ),
                          title: Row(
                            children: [
                              Icon(toolLook(ctx, t).icon, size: 22, weight: 300),
                              const SizedBox(width: 12),
                              Expanded(child: Text(toolLook(ctx, t).label)),
                            ],
                          ),
                          trailing: Switch(
                            key: ValueKey('barShow-${t.name}'),
                            value: !hidden.contains(t),
                            // la última visible no se puede apagar
                            onChanged: visibles == 1 && !hidden.contains(t)
                                ? null
                                : (v) => setS(() => v ? hidden.remove(t) : hidden.add(t)),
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
                order = List.of(ToolState.kBarTools);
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

bool _same(List<Tool> a, List<Tool> b) {
  if (a.length != b.length) return false;
  for (var i = 0; i < a.length; i++) {
    if (a[i] != b[i]) return false;
  }
  return true;
}
