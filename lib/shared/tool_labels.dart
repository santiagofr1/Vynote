import '../core/domain/domain.dart';
import '../l10n/app_localizations.dart';

// Nombres en pantalla de las herramientas; los ids viven en `core/domain/tools.dart`.

/// Puntas del lápiz (id guardado en el trazo, nombre en pantalla).
final tips = <(String, String Function(L))>[for (final id in tipIds) (id, _tipLabel(id))];

/// Tipos de trazo de la pintura (id guardado en `pp.st`, nombre en pantalla).
final paintStyles = <(String, String Function(L))>[for (final id in paintStyleIds) (id, _paintStyleLabel(id))];

/// Formas de la pintura decorativa (id guardado en el trazo, nombre en pantalla; sin 'none', que es de trazos viejos).
final paintShapes = <(String, String Function(L))>[
  for (final id in paintShapeIds)
    if (id != 'none') ('paint-$id', _paintShapeLabel('paint-$id')),
];

/// Formas exactas (id guardado en prefs, nombre en pantalla).
final shapeKinds = <(String, String Function(L))>[for (final id in shapeKindIds) (id, _shapeKindLabel(id))];

String Function(L) _tipLabel(String id) => switch (id) {
  'pen' => (l) => l.tipPen,
  'fountain' => (l) => l.tipFountain,
  'pencil' => (l) => l.tipPencil,
  'fine' => (l) => l.tipFine,
  'calli' => (l) => l.tipCalligraphy,
  'dotted' => (l) => l.tipDotted,
  'dashed' => (l) => l.tipDashed,
  'chalk' => (l) => l.tipChalk,
  'chisel' => (l) => l.tipChisel,
  'neon' => (l) => l.tipNeon,
  'double' => (l) => l.tipDouble,
  _ => (l) => id,
};

String Function(L) _paintStyleLabel(String id) => switch (id) {
  'brush' => (l) => l.paintStyleBrush,
  'hl' => (l) => l.paintStyleHighlighter,
  'marker' => (l) => l.paintStyleMarker,
  _ => (l) => id,
};

String Function(L) _paintShapeLabel(String id) => switch (id) {
  'paint-stars' => (l) => l.paintShapeStars,
  'paint-hearts' => (l) => l.paintShapeHearts,
  'paint-sparkles' => (l) => l.paintShapeSparkles,
  'paint-moons' => (l) => l.paintShapeMoons,
  'paint-dots' => (l) => l.paintShapeDots,
  'paint-circles' => (l) => l.paintShapeCircles,
  'paint-bangs' => (l) => l.paintShapeExclamations,
  'paint-bolts' => (l) => l.paintShapeBolts,
  'paint-ticks' => (l) => l.paintShapeTicks,
  'paint-crosses' => (l) => l.paintShapeCrosses,
  'paint-clouds' => (l) => l.paintShapeClouds,
  'paint-bubbles' => (l) => l.paintShapeBubbles,
  'paint-leaves' => (l) => l.paintShapeLeaves,
  'paint-paws' => (l) => l.paintShapePaws,
  'paint-triangles' => (l) => l.paintShapeTriangles,
  'paint-squares' => (l) => l.paintShapeSquares,
  'paint-diamonds' => (l) => l.paintShapeDiamonds,
  'paint-flowers' => (l) => l.paintShapeFlowers,
  'paint-notes' => (l) => l.paintShapeNotes,
  _ => (l) => id,
};

String Function(L) _shapeKindLabel(String id) => switch (id) {
  'line' => (l) => l.shapeKindLine,
  'arrow' => (l) => l.shapeKindArrow,
  'rect' => (l) => l.shapeKindRectangle,
  'circle' => (l) => l.shapeKindCircle,
  'ellipse' => (l) => l.shapeKindEllipse,
  'triangle' => (l) => l.shapeKindTriangle,
  _ => (l) => id,
};
