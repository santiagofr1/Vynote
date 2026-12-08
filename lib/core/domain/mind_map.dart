import 'dart:math' as math;
import 'dart:ui';

import 'notebook.dart';
import 'outline.dart';

/// Qué es un nodo del mapa: la raíz (el cuaderno), una sección o un título del índice.
enum MindKind { root, section, heading }

/// Un nodo del mapa mental. La posición ([rect]) la pone [layoutMindMap].
class MindNode {
  final String text;
  final MindKind kind;
  final int depth; // 0 la raíz, 1 sus hijos, etc.
  final List<MindNode> children = [];
  int branch = -1; // número de la rama de primer nivel de la que cuelga (-1 la raíz): da el color
  Rect rect = Rect.zero;
  MindNode(this.text, this.kind, this.depth);
}

class MindEdge {
  final MindNode from, to;
  const MindEdge(this.from, this.to);
}

/// El mapa ya acomodado: nodos (en orden de recorrido), aristas y el rectángulo que los contiene a todos.
class MindMap {
  final MindNode root;
  final List<MindNode> nodes;
  final List<MindEdge> edges;
  final Rect bounds;
  final double indent; // sangría de cada nivel dentro de una columna
  const MindMap(this.root, this.nodes, this.edges, this.bounds, this.indent);
}

/// Arma el árbol del índice: raíz = cuaderno; hijos = secciones con títulos (si el cuaderno tiene una sola sección, los
/// títulos cuelgan de la raíz); cada título cuelga del anterior de un nivel menos. [untitled] reemplaza los textos vacíos.
MindNode buildMindTree(Notebook nb, List<OutlineEntry> outline, String untitled) {
  String t(String s) {
    final v = s.trim();
    return v.isEmpty ? untitled : v;
  }

  final root = MindNode(t(nb.name), MindKind.root, 0);
  final single = nb.sections.length == 1;
  for (final sec in nb.sections) {
    final mine = [
      for (final e in outline)
        if (e.sectionId == sec.id) e,
    ];
    if (mine.isEmpty) continue;
    final base = single ? root : MindNode(t(sec.name), MindKind.section, 1);
    if (!single) root.children.add(base);
    final stack = <MindNode>[]; // el último título de cada nivel
    for (final e in mine) {
      final level = math.min(math.max(e.level, 1), stack.length + 1); // un nivel nunca salta más de uno
      stack.length = level - 1;
      final parent = stack.isEmpty ? base : stack.last;
      final n = MindNode(t(e.title), MindKind.heading, parent.depth + 1);
      parent.children.add(n);
      stack.add(n);
    }
  }
  _tag(root);
  return root;
}

void _tag(MindNode root) {
  for (var i = 0; i < root.children.length; i++) {
    void go(MindNode n) {
      n.branch = i;
      n.children.forEach(go);
    }

    go(root.children[i]);
  }
}

/// Acomoda el árbol de arriba hacia abajo: la raíz arriba al centro (su centro en x = 0, y = 0), debajo una columna por
/// cada hijo de la raíz (las secciones, o los títulos de nivel 1 si hay una sola) una al lado de la otra y, en cada
/// columna, sus descendientes uno debajo del otro con sangría de [indent] por nivel. Todo el conjunto queda centrado
/// bajo la raíz. [measure] da el tamaño de un nodo según su texto y su profundidad. [colGap] separa las columnas,
/// [vGap] los nodos de una columna y [rootGap] la raíz de las cabezas de columna.
MindMap layoutMindMap(
  MindNode root,
  Size Function(String text, int depth) measure, {
  double indent = 22,
  double colGap = 40,
  double vGap = 10,
  double rootGap = 56,
}) {
  Size sz(MindNode n) => measure(n.text, n.depth);

  // Coloca [n] con su esquina de arriba a la izquierda en (x, y) y sus hijos debajo, sangrados. Devuelve el borde de
  // abajo del subárbol y deja en [right] el borde derecho más lejano.
  double place(MindNode n, double x, double y, List<double> right) {
    final s = sz(n);
    n.rect = Rect.fromLTWH(x, y, s.width, s.height);
    right[0] = math.max(right[0], n.rect.right);
    var bottom = n.rect.bottom;
    for (final c in n.children) {
      bottom = place(c, x + indent, bottom + vGap, right);
    }
    return bottom;
  }

  final rs = sz(root);
  root.rect = Rect.fromLTWH(-rs.width / 2, 0, rs.width, rs.height);

  // ancho de cada columna: lo que mide su contenido más ancho
  final top = root.rect.bottom + rootGap;
  var x = 0.0;
  for (final col in root.children) {
    final right = [0.0];
    place(col, x, top, right);
    x = right[0] + colGap;
  }
  if (root.children.isNotEmpty) {
    final total = x - colGap;
    for (final col in root.children) {
      _shift(col, -total / 2, 0);
    }
  }

  final nodes = <MindNode>[];
  final edges = <MindEdge>[];
  void walk(MindNode n) {
    nodes.add(n);
    for (final c in n.children) {
      edges.add(MindEdge(n, c));
      walk(c);
    }
  }

  walk(root);
  var bounds = root.rect;
  for (final n in nodes) {
    bounds = bounds.expandToInclude(n.rect);
  }
  return MindMap(root, nodes, edges, bounds, indent);
}

void _shift(MindNode n, double dx, double dy) {
  n.rect = n.rect.shift(Offset(dx, dy));
  for (final c in n.children) {
    _shift(c, dx, dy);
  }
}

String _xmlAttr(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    switch (r) {
      case 0x26:
        b.write('&amp;');
      case 0x3C:
        b.write('&lt;');
      case 0x3E:
        b.write('&gt;');
      case 0x22:
        b.write('&quot;');
      case 0x0A:
        b.write('&#10;');
      case 0x0D:
        b.write('&#13;');
      case 0x09:
        b.write('&#9;');
      default:
        if (r < 0x20 || r == 0xFFFE || r == 0xFFFF || (r >= 0xD800 && r <= 0xDFFF)) continue; // no válidos en XML 1.0
        b.writeCharCode(r);
    }
  }
  return b.toString();
}

/// El mapa en formato FreeMind (`.mm`), que abren Freeplane, XMind y compañía.
String mindMapToFreeMind(MindNode root) {
  final b = StringBuffer('<?xml version="1.0" encoding="UTF-8"?>\n<map version="1.0.1">\n');
  void node(MindNode n, int indent) {
    final pad = '  ' * indent;
    final open = '$pad<node TEXT="${_xmlAttr(n.text)}"';
    if (n.children.isEmpty) {
      b.writeln('$open/>');
      return;
    }
    b.writeln('$open>');
    for (final c in n.children) {
      node(c, indent + 1);
    }
    b.writeln('$pad</node>');
  }

  node(root, 1);
  b.writeln('</map>');
  return b.toString();
}
