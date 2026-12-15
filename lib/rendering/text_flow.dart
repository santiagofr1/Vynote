import 'dart:math';
import 'dart:ui';

import '../core/domain/elements.dart';
import '../core/domain/geometry.dart';
import '../core/domain/outline.dart';
import '../core/domain/paper_layout.dart';
import '../core/domain/rich_text.dart';
import 'text_layout.dart';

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

/// Tolerancia al ver qué párrafos cubre una zona guardada: el archivo la redondea a 0,1 y no debe tocar al vecino.
const _boxTol = .3;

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
          if (r.top < ob.bottom - _boxTol && r.bottom > ob.top + _boxTol) idx.add(i);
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

/// Índices de los párrafos de [paras] (rects relativos al bloque) que se superponen con [box]; si ninguno (o sin [box]),
/// todos.
List<int> _overlapIdx(List<Rect> paras, Rect? box) {
  final idx = <int>[];
  if (box != null) {
    for (var i = 0; i < paras.length; i++) {
      final r = paras[i];
      if (r.top < box.bottom - _boxTol && r.bottom > box.top + _boxTol) idx.add(i);
    }
  }
  return idx.isEmpty ? [for (var i = 0; i < paras.length; i++) i] : idx;
}

Rect? _unionIdx(List<Rect> paras, Iterable<int> idx) {
  Rect? box;
  for (final j in idx) {
    if (j < 0 || j >= paras.length) continue;
    box = box == null ? paras[j] : box.expandToInclude(paras[j]);
  }
  return box;
}

/// Acomoda los títulos después de pasar a la hoja siguiente lo que no entra de un bloque (#53). Los títulos de
/// [fromHeads] (hoja k) cuyos párrafos siguen en [head] se quedan, con la zona y la altura de ahora; los que empiezan en
/// lo que se fue se mudan a [toHeads] (hoja k+1) y apuntan al bloque [next]. Los de [toHeads] que marcaban [contBefore]
/// (al que se le antepuso lo que se fue, [tailParas] párrafos) corren sus párrafos. Las zonas salen del layout real de
/// cada bloque, como en [mergeSheetFlow]. Se modifican las listas y los títulos en el lugar. [before] es el bloque antes
/// del corte; [head] lo que queda en la hoja k (null si no queda nada); [cutPara] el párrafo del corte. [toLine] es el
/// renglón de la hoja siguiente (por omisión, [line]).
void remapHeadsAfterOverflow({
  required List<Heading> fromHeads,
  required List<Heading> toHeads,
  required TextBlock before,
  required TextBlock? head,
  required TextBlock? contBefore,
  required TextBlock next,
  required int cutPara,
  required int tailParas,
  required double line,
  double? toLine,
  required double fromSheetTop,
  required double toSheetTop,
}) {
  final nextLayout = layoutBlock(next, toLine ?? line).paras;
  // (c) los que ya estaban en la hoja siguiente: se hace antes de mudar los otros, que ya apuntan a [next]
  if (contBefore != null) {
    final contLayout = layoutBlock(contBefore, toLine ?? line).paras;
    for (final h in toHeads) {
      if (!h.ids.contains(contBefore.id)) continue;
      final ob = h.box;
      if (ob != null) {
        final b = _unionIdx(nextLayout, [for (final i in _overlapIdx(contLayout, ob)) i + tailParas]);
        if (b != null) {
          h.box = b;
          h.y = next.y + b.top - toSheetTop;
        }
      } else {
        h.y = next.y - toSheetTop;
      }
      if (next.id != contBefore.id) {
        h.ids.remove(contBefore.id);
        if (!h.ids.contains(next.id)) h.ids.add(next.id);
      }
    }
  }
  // (a), (b), (d) los de la hoja de donde sale el texto
  final beforeLayout = layoutBlock(before, line).paras;
  final headLayout = head == null ? const <Rect>[] : layoutBlock(head, line).paras;
  final wholeMoved = head == null && contBefore == null && cutPara == 0;
  for (final h in List.of(fromHeads)) {
    if (!h.ids.contains(before.id)) continue;
    final ob = h.box;
    var stays = false;
    Rect? box;
    double? y;
    if (ob == null) {
      stays = head != null;
      if (stays) {
        y = head.y - fromSheetTop;
      } else {
        y = next.y - toSheetTop;
      }
    } else {
      final idx = _overlapIdx(beforeLayout, ob)..sort();
      final first = idx.first;
      // el corte a mitad de párrafo deja su primera parte en head
      final splitMid = head != null && head.body.paras.length > cutPara;
      stays = head != null && (first < cutPara || (first == cutPara && splitMid));
      if (stays) {
        box = _unionIdx(headLayout, idx.where((i) => i < headLayout.length));
        if (box != null) y = head.y + box.top - fromSheetTop;
      } else if (wholeMoved) {
        box = ob;
        y = next.y + ob.top - toSheetTop;
      } else {
        box = _unionIdx(nextLayout, [for (final i in idx) i - cutPara]);
        if (box != null) y = next.y + box.top - toSheetTop;
      }
    }
    if (box != null) h.box = box;
    if (y != null) h.y = y;
    if (!stays) {
      fromHeads.remove(h);
      h.ids.remove(before.id);
      if (!h.ids.contains(next.id)) h.ids.add(next.id);
      toHeads.add(h);
    }
  }
}
