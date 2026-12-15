part of 'pen_panel.dart';

/// Opciones de la herramienta Formas: qué forma, relleno con color y pegar a la cuadrícula. El borde usa el lápiz.
class _ShapePanel extends StatefulWidget {
  final ToolState ts;
  final VoidCallback onChange;
  const _ShapePanel({required this.ts, required this.onChange});
  @override
  State<_ShapePanel> createState() => _ShapePanelState();
}

class _ShapePanelState extends State<_ShapePanel> with _PanelParts<_ShapePanel> {
  ToolState get ts => widget.ts;

  void _set(VoidCallback f) {
    setState(f);
    widget.onChange();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final sub = TextStyle(fontSize: 12, color: cs.onSurfaceVariant);
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.l10n.shapesTitle, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          Row(children: [for (final (id, name) in shapeKinds) _kindCell(cs, id, name(context.l10n))]),
          const SizedBox(height: 14),
          _label(context.l10n.shapesBorder),
          Text(context.l10n.shapesBorderHint, style: sub),
          const SizedBox(height: 8),
          Wrap(
            children: [
              for (final (i, c) in ts.penFav.indexed)
                ColorDot(
                  key: Key('shapePen-${c.substring(1)}'),
                  color: c,
                  selected: ts.penFavSel == i,
                  onTap: () => _set(() => ts.useFavorite(i)),
                ),
            ],
          ),
          const Divider(height: 24),
          Row(
            children: [
              Expanded(child: _label(context.l10n.shapesFill)),
              Switch(
                key: const Key('shapeFillSwitch'),
                value: ts.shapeFill,
                onChanged: (v) => _set(() => ts.shapeFill = v),
              ),
            ],
          ),
          // el aviso y el color de relleno ocupan siempre su lugar (el aviso invisible, el color apagado sin relleno)
          Visibility(
            visible: !shapeFillable(ts.shapeKind),
            maintainSize: true,
            maintainAnimation: true,
            maintainState: true,
            child: Text(context.l10n.shapesNoFill, style: sub),
          ),
          const SizedBox(height: 6),
          _dimmed(
            ts.shapeFill,
            ColorChooser(
              color: ts.shapeFillColor,
              format: ts.colorFormat,
              onFormat: (f) => _set(() => ts.colorFormat = f),
              onPick: (hex, {required fromWheel}) => _set(() => ts.shapeFillColor = hex),
              onEyedropper: () => Navigator.of(context).pop(EyeTarget.shapeFill),
            ),
          ),
          const Divider(height: 24),
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _label(context.l10n.shapesSnapGrid),
                    Text(context.l10n.shapesSnapGridHint, style: sub),
                  ],
                ),
              ),
              Switch(
                key: const Key('shapeGridSwitch'),
                value: ts.shapeGrid,
                onChanged: (v) => _set(() => ts.shapeGrid = v),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _kindCell(ColorScheme cs, String id, String name) {
    final on = ts.shapeKind == id;
    return Expanded(
      child: GestureDetector(
        key: Key('shapeKind-$id'),
        onTap: () => _set(() => ts.shapeKind = id),
        child: AnimatedContainer(
          duration: kFastAnim,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.fromLTRB(2, 6, 2, 6),
          decoration: BoxDecoration(
            color: on ? cs.surfaceContainerHighest : cs.onSurface.withValues(alpha: .04),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: on ? cs.primary : Colors.transparent, width: 1.5),
          ),
          child: Column(
            children: [
              SizedBox(
                height: 30,
                width: 30,
                child: CustomPaint(painter: _KindIconPainter(id, on ? cs.primary : cs.onSurface)),
              ),
              const SizedBox(height: 4),
              Text(
                name,
                style: TextStyle(fontSize: 10.5, color: on ? cs.primary : cs.onSurface),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Dibujito de una forma del panel (las mismas que genera [exactShapePoints], en un cuadro de 30 x 30).
class _KindIconPainter extends CustomPainter {
  final String kind;
  final Color color;
  _KindIconPainter(this.kind, this.color);

  @override
  void paint(Canvas c, Size size) {
    final mid = size.center(Offset.zero);
    final pts = kind == 'circle'
        ? exactShapePoints(kind, mid, mid + Offset(size.width / 2 - 4, 0))
        : exactShapePoints(kind, const Offset(4, 4), Offset(size.width - 4, size.height - 4));
    final path = Path();
    for (var i = 0; i < pts.length; i += 3) {
      i == 0 ? path.moveTo(pts[i], pts[i + 1]) : path.lineTo(pts[i], pts[i + 1]);
    }
    c.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.8
        ..strokeJoin = StrokeJoin.round
        ..strokeCap = StrokeCap.round,
    );
  }

  @override
  bool shouldRepaint(_KindIconPainter o) => o.kind != kind || o.color != color;
}

/// Vértices de una forma suelta (para la muestra de las celdas).
class _VertSink implements ShapeSink {
  final pos = <Offset>[], cols = <Color>[], idx = <int>[];
  final Color color;
  _VertSink(this.color);
  @override
  int get count => pos.length;
  @override
  int v(double x, double y, [int c = 0]) {
    pos.add(Offset(x, y));
    cols.add(color);
    return pos.length - 1;
  }

  @override
  void tri(int a, int b, int c) => idx
    ..add(a)
    ..add(b)
    ..add(c);
}

/// Una forma de la pintura dibujada sola (en la celda del panel).
class _ShapePainter extends CustomPainter {
  final String shape;
  final Color color;
  _ShapePainter(this.shape, this.color);
  @override
  void paint(Canvas c, Size size) {
    final sink = _VertSink(color);
    paintShape(sink, shape, size.width / 2, size.height / 2, size.shortestSide / 2 - 1, 1.2, 0xFF000000);
    if (sink.idx.isEmpty) return;
    c.drawVertices(
      Vertices(VertexMode.triangles, sink.pos, colors: sink.cols, indices: sink.idx),
      BlendMode.dst,
      Paint(),
    );
  }

  @override
  bool shouldRepaint(_ShapePainter x) => x.shape != shape || x.color != color;
}
