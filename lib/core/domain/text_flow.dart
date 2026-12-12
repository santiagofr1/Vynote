import 'dart:math';
import 'dart:ui';

import '../../rendering/text_layout.dart';
import 'elements.dart';
import 'geometry.dart';
import 'outline.dart';
import 'paper_layout.dart';
import 'rich_text.dart';

/// El texto de una hoja es UN flujo de margen a margen (como en un procesador de texto): empieza en la x del margen
/// de la hoja y llega hasta el borde derecho menos un respiro. Mismos números que usa el editor al poner un texto.
double flowLeft(String size) => marginUnits(size) + 10;
double flowWidth(String size) => kW - flowLeft(size) - 30;

/// El bloque [t] ya es el flujo de una hoja de tamaño [size] (no transformado y en la x del margen).
bool isFlowBlock(TextBlock t, String size) => !t.transformed && (t.x - flowLeft(size)).abs() < 1;

/// Resultado de pasar los textos de una hoja al modelo de flujo.
class FlowMerge {
  /// El bloque único de la hoja (null si solo había bloques vacíos que se descartan).
  final TextBlock? merged;

  /// Ids de los bloques que desaparecen (los unidos al primero y los vacíos).
  final List<String> removed;
  const FlowMerge(this.merged, this.removed);
}

/// Junta los textos [blocks] (no transformados, de UNA hoja de tamaño [size] con renglón [line]) en un solo bloque de
/// flujo. Cada bloque queda debajo del anterior, con tantos párrafos vacíos como renglones de hueco tenía entre ellos
/// (los que estaban uno al lado del otro quedan uno debajo del otro). Los títulos de [heads] que marcaban esos bloques se
/// pasan al bloque nuevo (se modifican en el lugar), con su zona re-mapeada. [sheetTop] es la y global de la hoja.
/// Devuelve null si no hay nada que cambiar.
FlowMerge? mergeSheetFlow(
  List<TextBlock> blocks, {
  required double line,
  required String size,
  required List<Heading> heads,
  required double sheetTop,
}) {
  final removed = <String>[
    for (final b in blocks)
      if (b.body.isBlank) b.id,
  ];
  final live = [
    for (final b in blocks)
      if (!b.body.isBlank) b,
  ]..sort((a, b) => a.y != b.y ? a.y.compareTo(b.y) : a.x.compareTo(b.x));
  final left = flowLeft(size), width = flowWidth(size);
  if (live.isEmpty) {
    if (removed.isEmpty) return null;
    _dropIds(heads, removed.toSet());
    return FlowMerge(null, removed);
  }
  if (live.length == 1 && removed.isEmpty && isFlowBlock(live.first, size) && (live.first.w - width).abs() < 1) {
    return null;
  }
  final first = live.first;
  var body = first.body;
  TextBlock draft() => TextBlock(first.id, left, first.y, width, '', body: body);
  final offsets = <String, int>{first.id: 0}; // índice del primer párrafo de cada bloque viejo en el nuevo
  for (final b in live.skip(1)) {
    final prevBottom = first.y + textRect(draft(), line).height;
    final gap = max(0, ((b.y - prevBottom) / line).round());
    if (gap > 0) body = body.followedBy(RichBody([for (var i = 0; i < gap; i++) Para(const [])]));
    offsets[b.id] = body.paras.length;
    body = body.followedBy(b.body);
  }
  final merged = draft()..z = first.z;
  _remapHeads(heads, live, removed, merged, offsets, line, sheetTop);
  return FlowMerge(merged, [...removed, ...live.skip(1).map((b) => b.id)]);
}

/// Saca [gone] de los ids de los títulos.
void _dropIds(List<Heading> heads, Set<String> gone) {
  for (final h in heads) {
    h.ids.removeWhere(gone.contains);
  }
}

void _remapHeads(
  List<Heading> heads,
  List<TextBlock> live,
  List<String> removed,
  TextBlock merged,
  Map<String, int> offsets,
  double line,
  double sheetTop,
) {
  final byId = {for (final b in live) b.id: b};
  final mergedLayout = layoutBlock(merged, line).paras;
  for (final h in heads) {
    final mine = [
      for (final id in h.ids)
        if (byId.containsKey(id)) byId[id]!,
    ];
    final hadRemoved = h.ids.any(removed.contains);
    if (mine.isEmpty && !hadRemoved) continue;
    Rect? box;
    for (final old in mine) {
      final off = offsets[old.id]!;
      final oldParas = layoutBlock(old, line).paras;
      final idx = <int>[];
      final ob = h.box;
      if (ob != null) {
        for (var i = 0; i < oldParas.length; i++) {
          final r = oldParas[i];
          if (r.top < ob.bottom - .01 && r.bottom > ob.top + .01) idx.add(i);
        }
      }
      // sin zona propia: si el bloque no es el único del flujo, el título queda atado a todos sus párrafos
      if (idx.isEmpty && (ob != null || live.length > 1)) idx.addAll([for (var i = 0; i < oldParas.length; i++) i]);
      for (final i in idx) {
        final j = i + off;
        if (j >= mergedLayout.length) continue;
        box = box == null ? mergedLayout[j] : box.expandToInclude(mergedLayout[j]);
      }
    }
    h.ids.removeWhere((id) => byId.containsKey(id) || removed.contains(id));
    if (mine.isNotEmpty) h.ids.add(merged.id);
    if (box != null) {
      h.box = box;
      h.y = merged.y + box.top - sheetTop;
    }
  }
}
