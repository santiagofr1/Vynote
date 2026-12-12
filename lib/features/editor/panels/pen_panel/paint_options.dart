part of 'pen_panel.dart';

/// Panel del Decorador (pintura): arriba, fija, la vista previa de la franja; abajo (con scroll) el tipo de trazo, el
/// ancho y los tres componentes activables: fondo, brillo y formas (al menos uno queda prendido).
class _PaintPanel extends StatefulWidget {
  final ToolState ts;
  final VoidCallback onChange;
  const _PaintPanel({required this.ts, required this.onChange});
  @override
  State<_PaintPanel> createState() => _PaintPanelState();
}

class _PaintPanelState extends State<_PaintPanel> with _PanelParts<_PaintPanel> {
  ToolState get ts => widget.ts;
  PenPreset get p => ts.paint;
  PaintParams get pp => ts.paintParams;

  void _set(VoidCallback f) {
    setState(f);
    widget.onChange();
  }

  void _pp(PaintParams Function(PaintParams) f) => _set(() => ts.paintParams = f(pp));

  bool get _glitterOn => pp.glitter > 0;

  /// ¿Se puede apagar el componente? Solo si queda otro prendido.
  bool _canOff(bool bg, bool glitter, bool shapes) =>
      [pp.bg && bg, _glitterOn && glitter, pp.shapes && shapes].any((x) => x);

  Widget _switchRow(String label, Key key, bool on, bool canOff, ValueChanged<bool> set) => Row(
    children: [
      Expanded(child: _label(label)),
      Switch(key: key, value: on, onChanged: on && !canOff ? null : set),
    ],
  );

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        // fijo: siempre a la vista, aunque se scrolleen los ajustes
        Padding(
          padding: const EdgeInsets.fromLTRB(18, 16, 18, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(context.l10n.paintPanelTitle, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
              const SizedBox(height: 10),
              Container(
                key: const Key('paintPreview'),
                height: 72,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFEFB),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: const Color(0xFFDCD9D0)),
                ),
                child: CustomPaint(
                  painter: _SamplePainter(p.tip, p.color, p.width, p.opacity, pp),
                  size: Size.infinite,
                ),
              ),
            ],
          ),
        ),
        const Divider(height: 1),
        Flexible(
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(18, 14, 18, 18),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                _label(context.l10n.paintStroke),
                Row(children: [for (final (id, name) in paintStyles) _styleCell(scheme, id, name(context.l10n))]),
                const SizedBox(height: 10),
                _sliderRow(
                  context.l10n.paintWidth,
                  p.width.round().toString(),
                  Slider(
                    value: p.width.clamp(16.0, 70.0),
                    min: 16,
                    max: 70,
                    onChanged: (v) => _set(() => p.width = v.roundToDouble()),
                  ),
                ),
                const Divider(height: 20),
                _switchRow(
                  context.l10n.paintBackground,
                  const Key('paintBgSwitch'),
                  pp.bg,
                  _canOff(false, true, true),
                  (on) => _pp((q) => q.copyWith(bg: on)),
                ),
                _dimmed(
                  pp.bg,
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      _favSection(ts, _set),
                      const SizedBox(height: 12),
                      ColorChooser(
                        color: p.color,
                        format: ts.colorFormat,
                        onFormat: (f) => _set(() => ts.colorFormat = f),
                        onPick: (hex, {required fromWheel}) => _set(() => ts.setColor(hex)),
                        onEyedropper: () => Navigator.of(context).pop(EyeTarget.tool),
                      ),
                      const SizedBox(height: 4),
                      _sliderRow(
                        context.l10n.penOpacity,
                        '${(p.opacity * 100).round()}%',
                        Slider(
                          value: p.opacity.clamp(.2, 1.0),
                          min: .2,
                          max: 1,
                          onChanged: (v) => _set(() => p.opacity = (v * 100).round() / 100),
                        ),
                      ),
                    ],
                  ),
                ),
                const Divider(height: 20),
                _switchRow(
                  context.l10n.paintGlitter,
                  const Key('paintGlitterSwitch'),
                  _glitterOn,
                  _canOff(true, false, true),
                  (on) => _pp((q) => q.copyWith(glitter: on ? .5 : 0)),
                ),
                _dimmed(
                  _glitterOn,
                  _sliderRow(
                    context.l10n.paintAmount,
                    '${(pp.glitter * 100).round()}%',
                    Slider(
                      value: pp.glitter.clamp(.05, 1.0),
                      min: .05,
                      onChanged: (v) => _pp((q) => q.copyWith(glitter: (v * 100).round() / 100)),
                    ),
                  ),
                ),
                const Divider(height: 20),
                _switchRow(
                  context.l10n.shapesTitle,
                  const Key('paintShapesSwitch'),
                  pp.shapes,
                  _canOff(true, true, false),
                  (on) => _pp((q) => q.copyWith(shapes: on)),
                ),
                _dimmed(
                  pp.shapes,
                  Column(crossAxisAlignment: CrossAxisAlignment.start, children: _shapeOptions(scheme)),
                ),
              ],
            ),
          ),
        ),
      ],
    );
  }

  /// Una opción del tipo de trazo, con su muestra (usa el color, el ancho y los ajustes actuales, con el fondo prendido).
  Widget _styleCell(ColorScheme scheme, String id, String name) {
    final on = pp.style == id;
    return Expanded(
      child: GestureDetector(
        key: Key('paintSt-$id'),
        onTap: () => _pp((q) => q.copyWith(style: id)),
        child: AnimatedContainer(
          duration: kFastAnim,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
          decoration: BoxDecoration(
            color: on ? scheme.surfaceContainerHighest : scheme.onSurface.withValues(alpha: .04),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: on ? scheme.primary : Colors.transparent, width: 1.5),
          ),
          child: Column(
            children: [
              Container(
                height: 40,
                width: double.infinity,
                clipBehavior: Clip.antiAlias,
                decoration: BoxDecoration(color: const Color(0xFFFFFEFB), borderRadius: BorderRadius.circular(8)),
                child: CustomPaint(
                  painter: _SamplePainter(
                    p.tip,
                    p.color,
                    min(p.width, 22),
                    p.opacity,
                    pp.copyWith(style: id, bg: true),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                name,
                style: TextStyle(fontSize: 11.5, color: on ? scheme.primary : scheme.onSurface),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }

  /// Grilla de formas, color (Auto, paleta, recientes, propio), cantidad y tamaño.
  List<Widget> _shapeOptions(ColorScheme scheme) {
    final custom = pp.shapeColor != null && pp.shapeColor!.startsWith('#') ? pp.shapeColor! : '#ffffff';
    return [
      Wrap(
        spacing: 6,
        runSpacing: 6,
        children: [
          for (final (id, name) in paintShapes)
            GestureDetector(
              key: Key('paintShape-$id'),
              onTap: () => _set(() => p.tip = id),
              child: AnimatedContainer(
                duration: kFastAnim,
                width: 56,
                height: 62,
                padding: const EdgeInsets.fromLTRB(2, 6, 2, 4),
                decoration: BoxDecoration(
                  color: p.tip == id ? scheme.surfaceContainerHighest : scheme.onSurface.withValues(alpha: .04),
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(color: p.tip == id ? scheme.primary : Colors.transparent, width: 1.5),
                ),
                // el nombre toma lo que sobre (con la letra del sistema agrandada no desborda la celda)
                child: Column(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    SizedBox(
                      height: 28,
                      width: 28,
                      child: CustomPaint(
                        painter: _ShapePainter(id.substring(6), scheme.onSurface.withValues(alpha: .75)),
                      ),
                    ),
                    const SizedBox(height: 2),
                    Flexible(
                      child: Text(
                        name(context.l10n),
                        style: TextStyle(fontSize: 10.5, color: p.tip == id ? scheme.primary : scheme.onSurface),
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                      ),
                    ),
                  ],
                ),
              ),
            ),
        ],
      ),
      const SizedBox(height: 12),
      ColorChooser(
        color: custom,
        format: ts.colorFormat,
        onFormat: (f) => _set(() => ts.colorFormat = f),
        onPick: (hex, {required fromWheel}) => _pp((q) => q.copyWith(shapeColor: hex)),
        onEyedropper: () => Navigator.of(context).pop(EyeTarget.paintShape),
        extras: Wrap(
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            // "Auto": el color de cada forma (blanco, fondo aclarado, dorado)
            GestureDetector(
              behavior: HitTestBehavior.opaque,
              onTap: () => _pp((q) => q.copyWith(autoColor: true)),
              child: Container(
                key: const Key('paintShapeAuto'),
                constraints: const BoxConstraints(minHeight: 40),
                margin: const EdgeInsets.only(right: 6),
                alignment: Alignment.center,
                child: Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(15),
                    border: Border.all(
                      color: pp.shapeColor == null ? kAccent : const Color(0x33000000),
                      width: pp.shapeColor == null ? 2 : 1,
                    ),
                  ),
                  child: Text(context.l10n.paintAuto, style: const TextStyle(fontSize: 12)),
                ),
              ),
            ),
            for (final c in const ['light', 'dark'])
              ColorDot(
                key: Key('shapeColor-$c'),
                color: _shapeSwatch(c),
                selected: c == pp.shapeColor,
                onTap: () => _pp((q) => q.copyWith(shapeColor: c)),
              ),
          ],
        ),
      ),
      const SizedBox(height: 6),
      _sliderRow(
        context.l10n.paintAmount,
        '${(pp.density * 100).round()}%',
        Slider(
          value: pp.density,
          onChanged: (v) => _pp((q) => q.copyWith(density: (v * 100).round() / 100)),
        ),
      ),
      _sliderRow(
        context.l10n.paintSize,
        '${(pp.size * 100).round()}%',
        Slider(
          value: pp.size,
          onChanged: (v) => _pp((q) => q.copyWith(size: (v * 100).round() / 100)),
        ),
      ),
    ];
  }

  /// Color para mostrar de una opción de forma ('light' / 'dark' salen del fondo).
  String _shapeSwatch(String c) {
    if (c != 'light' && c != 'dark') return c;
    final bg = parseColor(p.color);
    final t = c == 'light' ? Color.lerp(bg, Colors.white, .6)! : Color.lerp(bg, Colors.black, .35)!;
    return hexOfColor(t);
  }
}
