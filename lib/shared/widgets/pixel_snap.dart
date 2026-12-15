import 'package:flutter/rendering.dart';
import 'package:flutter/widgets.dart';

/// Dibuja a [child] corrido a lo sumo medio píxel para que su esquina caiga justo sobre un píxel de la pantalla.
/// Es para el papel del editor: si su capa queda a medio píxel (scroll, hoja centrada), las rayas de un píxel se
/// reparten en dos filas a media intensidad y en un monitor con poco contraste desaparecen (#66).
/// [repaint] (los scrolls): al moverse, la posición en pantalla cambia sin que esto se vuelva a dibujar; con él se
/// vuelve a acomodar. Con [enabled] falso no hace nada.
class PixelSnap extends SingleChildRenderObjectWidget {
  const PixelSnap({super.key, this.enabled = true, this.repaint, super.child});
  final bool enabled;
  final Listenable? repaint;

  @override
  RenderPixelSnap createRenderObject(BuildContext context) => RenderPixelSnap(enabled, repaint);

  @override
  void updateRenderObject(BuildContext context, RenderPixelSnap renderObject) => renderObject
    ..enabled = enabled
    ..repaint = repaint;
}

class RenderPixelSnap extends RenderProxyBox {
  RenderPixelSnap(this._enabled, this._repaint);

  bool _enabled;
  set enabled(bool v) {
    if (v == _enabled) return;
    _enabled = v;
    markNeedsPaint();
  }

  Listenable? _repaint;
  set repaint(Listenable? v) {
    if (v == _repaint) return;
    if (attached) _repaint?.removeListener(markNeedsPaint);
    _repaint = v;
    if (attached) _repaint?.addListener(markNeedsPaint);
  }

  @override
  void attach(PipelineOwner owner) {
    super.attach(owner);
    _repaint?.addListener(markNeedsPaint);
  }

  @override
  void detach() {
    _repaint?.removeListener(markNeedsPaint);
    super.detach();
  }

  @override
  void paint(PaintingContext context, Offset offset) {
    final c = child;
    if (c == null) return;
    if (!_enabled) return context.paintChild(c, offset);
    // la transformación hasta la raíz llega en píxeles físicos (incluye la densidad de la pantalla)
    final m = getTransformTo(null);
    final sx = m.storage[0], sy = m.storage[5];
    // solo con traslación y escala sin giro; si no, no hay grilla de píxeles a la que alinear
    if (sx <= 0 || sy <= 0 || m.storage[1] != 0 || m.storage[4] != 0) return context.paintChild(c, offset);
    final p = MatrixUtils.transformPoint(m, Offset.zero);
    final fix = Offset((p.dx.roundToDouble() - p.dx) / sx, (p.dy.roundToDouble() - p.dy) / sy);
    context.paintChild(c, offset + fix);
  }
}
