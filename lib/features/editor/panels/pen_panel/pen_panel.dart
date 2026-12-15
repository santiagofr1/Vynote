import 'dart:async';
import 'dart:math';
import 'dart:ui' show Vertices, VertexMode;

import 'package:flutter/services.dart' show HapticFeedback;
import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';
import '../../../../core/theme/colors.dart';
import '../../../../core/theme/metrics.dart';
import '../../../../l10n/l10n.dart';
import '../../../../rendering/stroke_painter.dart';
import '../../../../shared/tool_labels.dart';
import '../../tools/eyedropper.dart';
import '../color_chooser.dart';

part 'laser_options.dart';
part 'paint_options.dart';
part 'panel_parts.dart';
part 'pen_options.dart';
part 'shape_options.dart';

/// Pantalla ancha y baja (la tablet en horizontal): el panel del lápiz va en dos columnas para que entre entero, sin scroll.
bool _wideLayout(BuildContext context) {
  final s = MediaQuery.sizeOf(context);
  return s.width >= 900 && s.width > s.height;
}

/// Trazo de muestra (una ola con presión variable) para previsualizar una punta.
Stroke _sampleStroke(String tip, String color, double w, double o, Size size, [PaintParams? pp]) {
  final pts = <double>[];
  if (pp != null || isPaint(tip)) {
    // la pintura se muestra en una S suave (con las puntas a la vista) que deja ver cómo toma las curvas
    final x0 = w * .4 + 6;
    final amp = max(0.0, (size.height - w * .9) / 2 - 2);
    for (var i = 0; i < 60; i++) {
      final t = i / 59;
      pts.addAll([x0 + (size.width - 2 * x0) * t, size.height / 2 + sin(t * 2 * pi) * amp, .5]);
    }
    return Stroke('preview', tip, color, w, pts, o, pp);
  }
  const n = 60;
  for (var i = 0; i < n; i++) {
    final t = i / (n - 1);
    final x = 8 + t * (size.width - 16);
    final y = size.height / 2 + sin(t * pi * 2) * size.height * .28;
    pts.addAll([x, y, .25 + .7 * sin(t * pi)]);
  }
  return Stroke('preview', tip, color, w, pts, o);
}

class _SamplePainter extends CustomPainter {
  final String tip, color;
  final double w, o;
  final PaintParams? pp;
  _SamplePainter(this.tip, this.color, this.w, this.o, [this.pp]);
  @override
  void paint(Canvas c, Size size) => paintStroke(c, _sampleStroke(tip, color, w, o, size, pp));
  @override
  bool shouldRepaint(_SamplePainter x) => x.tip != tip || x.color != color || x.w != w || x.o != o || x.pp != pp;
}

/// Opciones del lápiz, del resaltador o del Decorador (pintura) (según la herramienta actual): punta, grosor, opacidad,
/// color y goma. [align]: del lado de la barra. [onChange] se llama en cada cambio.
/// Al cerrarse, el color elegido entra a "recientes" y se avisa con [onChange]. Va después del cierre y no en el `dispose`
/// del panel: ahí el árbol está bloqueado y el `setState` del editor tira una excepción.
/// Devuelve el destino del cuentagotas si se lo tocó (el panel se cierra y el editor pone el modo cuentagotas), o null.
Future<EyeTarget?> showPenPanel(
  BuildContext context,
  ToolState ts,
  VoidCallback onChange, {
  Alignment align = Alignment.topCenter,
}) {
  return showDialog<EyeTarget>(
    context: context,
    barrierColor: Colors.black12,
    builder: (ctx) => Align(
      alignment: align,
      child: Padding(
        padding: align == Alignment.topCenter
            ? const EdgeInsets.only(top: 64)
            : align == Alignment.centerLeft
            ? const EdgeInsets.only(left: 70)
            : const EdgeInsets.only(right: 70),
        child: Material(
          color: Theme.of(ctx).colorScheme.surfaceContainerLow,
          elevation: 12,
          borderRadius: BorderRadius.circular(18),
          child: ConstrainedBox(
            constraints: BoxConstraints(
              maxWidth: _wideLayout(ctx) && ts.tool != Tool.laser ? 900 : 460,
              // arriba: debajo de la barra (64) con un margen; a los costados, centrado con margen arriba y abajo
              maxHeight: MediaQuery.of(ctx).size.height - (align == Alignment.topCenter ? 64 + 12 : 24),
            ),
            child: ts.tool == Tool.eraser
                ? _EraserPanel(ts: ts, onChange: onChange)
                : ts.tool == Tool.laser
                ? _LaserPanel(ts: ts, onChange: onChange)
                : ts.tool == Tool.paint
                ? _PaintPanel(ts: ts, onChange: onChange)
                : ts.tool == Tool.shape
                ? _ShapePanel(ts: ts, onChange: onChange)
                : _PenPanel(ts: ts, onChange: onChange),
          ),
        ),
      ),
    ),
  ).then((target) {
    onChange();
    return target;
  });
}
