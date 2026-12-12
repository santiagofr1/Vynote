part of 'pen_panel.dart';

class _PenPanel extends StatefulWidget {
  final ToolState ts;
  final VoidCallback onChange;
  const _PenPanel({required this.ts, required this.onChange});
  @override
  State<_PenPanel> createState() => _PenPanelState();
}

class _PenPanelState extends State<_PenPanel> with _PanelParts<_PenPanel> {
  ToolState get ts => widget.ts;
  bool get isHl => ts.tool == Tool.hl;

  void _set(VoidCallback f) {
    setState(f);
    widget.onChange();
  }

  @override
  Widget build(BuildContext context) {
    final p = ts.current;
    final wide = _wideLayout(context);
    final header = Text(
      isHl ? context.l10n.penPanelHighlighter : context.l10n.penPanelPencil,
      style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700),
    );
    // punta, vista previa, grosor, opacidad y figuras inteligentes
    final tipsAndSliders = [..._tips(p), ..._previewAndSliders(p, wide), _smartShapes()];
    // goma, abajo del color; favoritos y color
    final eraser = _eraser(wide), colors = _colors(p, wide);

    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: wide
          // tablet en horizontal: punta y grosor a la izquierda, color y goma a la derecha
          ? Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [header, const SizedBox(height: 12), ...tipsAndSliders],
                  ),
                ),
                const SizedBox(width: 22),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [...colors, ...eraser]),
                ),
              ],
            )
          : Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                header,
                const SizedBox(height: 12),
                ...tipsAndSliders,
                const SizedBox(height: 6),
                ...colors,
                ...eraser,
              ],
            ),
    );
  }

  /// Las puntas (solo el lápiz; el resaltador no tiene).
  List<Widget> _tips(PenPreset p) => [
    if (!isHl) ...[
      _label(context.l10n.penTip),
      // las puntas van de a 4 por fila (con 11 no entran en una)
      for (var i = 0; i < tips.length; i += 4)
        Padding(
          padding: EdgeInsets.only(top: i == 0 ? 0 : 6),
          child: Row(
            children: [
              for (var j = i; j < i + 4; j++)
                if (j < tips.length)
                  _tipCell(p, tips[j].$1, tips[j].$2(context.l10n))
                else
                  const Expanded(child: SizedBox()),
            ],
          ),
        ),
      const SizedBox(height: 12),
    ],
  ];

  /// Vista previa con los valores actuales, grosor y opacidad.
  List<Widget> _previewAndSliders(PenPreset p, bool wide) {
    final minW = isHl ? 6.0 : .6, maxW = isHl ? 60.0 : 16.0;
    return [
      // vista previa con los valores actuales
      Container(
        height: wide ? 48 : 64,
        decoration: BoxDecoration(
          color: const Color(0xFFFFFEFB),
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFDCD9D0)),
        ),
        child: CustomPaint(painter: _SamplePainter(p.tip, p.color, p.width, p.opacity), size: Size.infinite),
      ),
      const SizedBox(height: 10),

      _sliderRow(
        context.l10n.penWidth,
        p.width.toStringAsFixed(p.width < 10 ? 1 : 0),
        Slider(
          value: p.width.clamp(minW, maxW),
          min: minW,
          max: maxW,
          onChanged: (v) => _set(() => p.width = (v * 10).round() / 10),
        ),
      ),
      _sliderRow(
        context.l10n.penOpacity,
        '${(p.opacity * 100).round()}%',
        Slider(value: p.opacity, min: .1, max: 1, onChanged: (v) => _set(() => p.opacity = (v * 100).round() / 100)),
      ),
      const SizedBox(height: 6),
    ];
  }

  Widget _smartShapes() => Row(
    children: [
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            _label(context.l10n.penSmartShapes),
            Text(
              context.l10n.penSmartShapesHint,
              style: TextStyle(fontSize: 12, color: Theme.of(context).colorScheme.onSurfaceVariant),
            ),
          ],
        ),
      ),
      Switch(key: const Key('shapeSnapSwitch'), value: ts.shapeSnap, onChanged: (v) => _set(() => ts.shapeSnap = v)),
    ],
  );

  /// La goma, abajo del color (en horizontal sin divisor: la columna derecha, con la rueda, es la más alta).
  List<Widget> _eraser(bool wide) => [
    if (!isHl) ...[
      if (wide)
        const SizedBox(height: 8)
      else ...[
        const SizedBox(height: 14),
        const Divider(height: 1),
        const SizedBox(height: 12),
      ],
      _label(context.l10n.penEraser),
      Wrap(
        runSpacing: 6,
        children: [
          for (var i = 0; i < 3; i++)
            Padding(
              padding: const EdgeInsets.only(right: 8),
              child: ChoiceChip(
                showCheckmark: false,
                label: Text(
                  [context.l10n.penEraserSmall, context.l10n.penEraserMedium, context.l10n.penEraserLarge][i],
                ),
                selected: ts.eraserSize == i,
                onSelected: (_) => _set(() => ts.eraserSize = i),
              ),
            ),
        ],
      ),
    ],
  ];

  /// Favoritos y color.
  List<Widget> _colors(PenPreset p, bool wide) => [
    _favSection(ts, _set),
    SizedBox(height: wide ? 6 : 12),
    ColorChooser(
      color: p.color,
      onPick: (hex, {required fromWheel}) => _set(() => ts.setColor(hex)),
      format: ts.colorFormat,
      onFormat: (f) => _set(() => ts.colorFormat = f),
      onEyedropper: () => Navigator.of(context).pop(EyeTarget.tool),
    ),
  ];

  /// Una punta de la lista con su muestra.
  Widget _tipCell(PenPreset p, String id, String name) {
    final scheme = Theme.of(context).colorScheme;
    return Expanded(
      child: GestureDetector(
        key: Key('tip-$id'),
        onTap: () => _set(() => p.tip = id),
        child: AnimatedContainer(
          duration: kFastAnim,
          margin: const EdgeInsets.symmetric(horizontal: 3),
          padding: const EdgeInsets.fromLTRB(4, 6, 4, 6),
          decoration: BoxDecoration(
            color: p.tip == id ? scheme.surfaceContainerHighest : scheme.onSurface.withValues(alpha: .04),
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: p.tip == id ? scheme.primary : Colors.transparent, width: 1.5),
          ),
          child: Column(
            children: [
              // la muestra va sobre color papel (como la vista previa grande): se ve igual en tema claro y oscuro
              Container(
                height: 30,
                width: double.infinity,
                decoration: BoxDecoration(
                  color: const Color(0xFFFFFEFB),
                  borderRadius: BorderRadius.circular(8),
                  border: Border.all(color: const Color(0xFFDCD9D0)),
                ),
                child: CustomPaint(
                  painter: _SamplePainter(id, p.color, id == 'fine' ? 2.5 : (id == 'neon' ? 2.2 : 3.2), 1),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                name,
                style: TextStyle(fontSize: 11.5, color: p.tip == id ? scheme.primary : scheme.onSurface),
                overflow: TextOverflow.ellipsis,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

/// Panel de la goma (escritorio): solo los tamaños.
class _EraserPanel extends StatefulWidget {
  final ToolState ts;
  final VoidCallback onChange;
  const _EraserPanel({required this.ts, required this.onChange});
  @override
  State<_EraserPanel> createState() => _EraserPanelState();
}

class _EraserPanelState extends State<_EraserPanel> {
  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final names = [l.penEraserSmall, l.penEraserMedium, l.penEraserLarge];
    return Padding(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(l.penPanelEraser, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          Wrap(
            runSpacing: 6,
            children: [
              for (var i = 0; i < 3; i++)
                Padding(
                  padding: const EdgeInsets.only(right: 8),
                  child: ChoiceChip(
                    key: ValueKey('eraserSize-$i'),
                    showCheckmark: false,
                    label: Text(names[i]),
                    selected: widget.ts.eraserSize == i,
                    onSelected: (_) {
                      setState(() => widget.ts.eraserSize = i);
                      widget.onChange();
                    },
                  ),
                ),
            ],
          ),
        ],
      ),
    );
  }
}
