import 'dart:math';

import 'package:flutter/gestures.dart' show EagerGestureRecognizer;
import 'package:flutter/services.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../../core/theme/colors.dart';
import '../../../l10n/l10n.dart';

/// Muestra de color redonda de los paneles: círculo de 30 (el elegido, con borde blanco y aro [kAccent]) en un área de
/// toque de [hit] (40 como mínimo en tablet; en un panel angosto se achica para que entren las columnas).
class ColorDot extends StatelessWidget {
  final String color;
  final bool selected;
  final VoidCallback onTap;
  final double hit;
  const ColorDot({super.key, required this.color, required this.selected, required this.onTap, this.hit = 40});

  @override
  Widget build(BuildContext context) {
    final d = min(30.0, hit - 6);
    return GestureDetector(
      behavior: HitTestBehavior.opaque,
      onTap: onTap,
      child: SizedBox(
        width: hit,
        height: hit,
        child: Center(child: _dot(context, color, selected, d)),
      ),
    );
  }

  static Widget _dot(BuildContext context, String c, bool on, double d) => Container(
    width: d,
    height: d,
    decoration: BoxDecoration(
      color: parseColor(c),
      shape: BoxShape.circle,
      border: Border.all(
        color: on ? Colors.white : Theme.of(context).colorScheme.outline.withValues(alpha: .55),
        width: on ? 3 : 1,
      ),
      boxShadow: on ? const [BoxShadow(color: kAccent, spreadRadius: 2)] : null,
    ),
  );
}

/// Un favorito: tocar lo elige; mantener apretado ([onLongPress]) abre el menú para borrarlo.
class FavoriteDot extends StatelessWidget {
  final String color;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onLongPress;
  const FavoriteDot({super.key, required this.color, required this.selected, required this.onTap, this.onLongPress});

  @override
  Widget build(BuildContext context) => GestureDetector(
    behavior: HitTestBehavior.opaque,
    onTap: onTap,
    onLongPress: onLongPress,
    child: SizedBox(width: 40, height: 40, child: Center(child: ColorDot._dot(context, color, selected, 30))),
  );
}

/// El "+" que suma un favorito nuevo (con el color actual).
class AddFavoriteDot extends StatelessWidget {
  final VoidCallback onTap;
  const AddFavoriteDot({super.key, required this.onTap});

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final label = context.l10n.penFavAdd;
    return Tooltip(
      message: label,
      child: Semantics(
        button: true,
        label: label,
        child: GestureDetector(
          behavior: HitTestBehavior.opaque,
          onTap: onTap,
          child: SizedBox(
            width: 40,
            height: 40,
            child: Center(
              child: Container(
                width: 30,
                height: 30,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  border: Border.all(color: cs.outline, width: 1.5),
                ),
                child: Icon(Icons.add, size: 18, color: cs.onSurfaceVariant),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// El selector de color de todos los paneles: encabezado (color actual y cuentagotas) y la rueda con el campo de texto (HEX, RGB o HSL). [extras] va entre el encabezado y la rueda (el Decorador pone ahí Auto / Claro / Oscuro).
/// [onPick] avisa un color nuevo: [fromWheel] es verdadero si sale de la rueda o del hex. Con [onEyedropper] nulo no hay cuentagotas.
class ColorChooser extends StatefulWidget {
  final String color;
  final Widget? extras;
  final void Function(String hex, {required bool fromWheel}) onPick;
  final VoidCallback? onEyedropper;

  /// Cómo se escribe el color en el campo: 'hex', 'rgb' o 'hsl'. [onFormat] avisa cuando se elige otro (#83).
  final String format;
  final ValueChanged<String>? onFormat;
  const ColorChooser({
    super.key,
    required this.color,
    required this.onPick,
    this.extras,
    this.onEyedropper,
    this.format = 'hex',
    this.onFormat,
  });
  @override
  State<ColorChooser> createState() => _ColorChooserState();
}

class _ColorChooserState extends State<ColorChooser> {
  // HSV propio: el tono no se pierde en los grises; se vuelve a sincronizar si el color cambia desde afuera
  late HSVColor hsv = HSVColor.fromColor(parseColor(widget.color));
  late String fmt = widget.format;
  late final hex = TextEditingController(text: _textOf(widget.color));
  final hexFocus = FocusNode();
  bool hexError = false;

  /// El color [hexColor] ('#rrggbb') escrito en el formato elegido: "FF8800", "255, 136, 0" o "32, 100%, 50%".
  String _textOf(String hexColor) {
    final c = parseColor(hexColor);
    switch (fmt) {
      case 'rgb':
        return '${(c.r * 255).round()}, ${(c.g * 255).round()}, ${(c.b * 255).round()}';
      case 'hsl':
        final l = HSLColor.fromColor(c);
        return '${l.hue.round() % 360}, ${(l.saturation * 100).round()}%, ${(l.lightness * 100).round()}%';
      default:
        return hexColor.substring(1).toUpperCase();
    }
  }

  @override
  void didUpdateWidget(ColorChooser old) {
    super.didUpdateWidget(old);
    if (widget.format != old.format && widget.format != fmt) {
      fmt = widget.format;
      _syncHex();
    }
    if (widget.color != old.color) {
      // el que salió de acá vuelve igual y no se toca; uno de afuera sí
      if (widget.color != hexOfColor(hsv.toColor())) hsv = HSVColor.fromColor(parseColor(widget.color));
      _syncHex();
    }
  }

  @override
  void dispose() {
    hex.dispose();
    hexFocus.dispose();
    super.dispose();
  }

  void _syncHex() {
    if (hexFocus.hasFocus) return; // no se pisa lo que se está tipeando
    final t = _textOf(widget.color);
    if (hex.text != t) hex.text = t;
    if (hexError) setState(() => hexError = false);
  }

  void _setHsv(HSVColor c) {
    setState(() => hsv = c);
    final h = hexOfColor(c.toColor());
    if (!hexFocus.hasFocus) hex.text = _textOf(h);
    widget.onPick(h, fromWheel: true);
  }

  /// Aplica el texto del campo según el formato: hex de 6 cifras (o 3, que se duplican), "R, G, B" (0 a 255) o
  /// "H, S%, L%" (0 a 360, 0 a 100, 0 a 100). Si no es válido no toca nada y marca el error (solo al confirmar).
  void _applyText(String text, {required bool submit}) {
    final Color? color = switch (fmt) {
      'rgb' => _parseRgb(text),
      'hsl' => _parseHsl(text),
      _ => _parseHex(text, submit: submit),
    };
    if (color == null) {
      setState(() => hexError = submit);
      return;
    }
    final h = hexOfColor(color);
    setState(() {
      hexError = false;
      hsv = HSVColor.fromColor(color);
    });
    if (submit) hex.text = _textOf(h); // un hex de 3 cifras, o un RGB con espacios de más, queda normalizado
    widget.onPick(h, fromWheel: true);
  }

  Color? _parseHex(String text, {required bool submit}) {
    var t = text.trim().replaceFirst('#', '');
    if (t.length == 3 && submit) t = t.split('').map((e) => e + e).join();
    return RegExp(r'^[0-9a-fA-F]{6}$').hasMatch(t) ? parseColor('#${t.toLowerCase()}') : null;
  }

  /// Tres enteros entre 0 y [max] separados por comas y/o espacios (se ignora el %); null si el texto no es así.
  List<int>? _triple(String text, int max) {
    final parts = text.replaceAll('%', '').split(RegExp(r'[,\s]+')).where((s) => s.isNotEmpty).toList();
    if (parts.length != 3) return null;
    final v = [for (final p in parts) int.tryParse(p)];
    return v.contains(null) || v.any((n) => n! < 0 || n > max) ? null : v.cast<int>();
  }

  Color? _parseRgb(String text) {
    final v = _triple(text, 255);
    return v == null ? null : Color.fromARGB(255, v[0], v[1], v[2]);
  }

  Color? _parseHsl(String text) {
    final v = _triple(text, 360);
    if (v == null || v[1] > 100 || v[2] > 100) return null;
    return HSLColor.fromAHSL(1, (v[0] % 360).toDouble(), v[1] / 100, v[2] / 100).toColor();
  }

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        _header(cs),
        if (widget.extras != null) ...[const SizedBox(height: 8), widget.extras!],
        const SizedBox(height: 8),
        _wheelBody(cs),
      ],
    );
  }

  Widget _header(ColorScheme cs) {
    return Row(
      children: [
        Expanded(
          child: Row(
            children: [
              Flexible(
                child: Text(
                  context.l10n.penColor,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(fontSize: 13, color: cs.onSurfaceVariant, fontWeight: FontWeight.w600),
                ),
              ),
              const SizedBox(width: 10),
              Container(
                width: 18,
                height: 18,
                decoration: BoxDecoration(
                  color: parseColor(widget.color),
                  shape: BoxShape.circle,
                  border: Border.all(color: const Color(0x33000000)),
                ),
              ),
              const SizedBox(width: 6),
              Flexible(
                child: Text(
                  widget.color.toUpperCase(),
                  key: const Key('colorHexLabel'),
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontFeatures: [FontFeature.tabularFigures()]),
                ),
              ),
            ],
          ),
        ),
        if (widget.onEyedropper != null) ...[
          const SizedBox(width: 8),
          IconButton(
            key: const Key('eyedropper'),
            tooltip: context.l10n.colorEyedropper,
            onPressed: widget.onEyedropper,
            icon: Icon(Icons.colorize_outlined, size: 20, semanticLabel: context.l10n.colorEyedropper),
            style: IconButton.styleFrom(
              minimumSize: const Size(40, 40),
              padding: EdgeInsets.zero,
              foregroundColor: cs.onSurfaceVariant,
            ),
          ),
        ],
      ],
    );
  }

  /// Cambia el formato del campo y lo reescribe con el color de ahora.
  void _setFormat(String f) {
    if (f == fmt) return;
    setState(() {
      fmt = f;
      hexError = false;
    });
    hex.text = _textOf(hexOfColor(hsv.toColor()));
    widget.onFormat?.call(f);
  }

  Widget _wheelBody(ColorScheme cs) {
    final isHex = fmt == 'hex';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.center,
      children: [
        ColorWheel(hsv: hsv, onChanged: _setHsv),
        const SizedBox(height: 10),
        SegmentedButton<String>(
          key: const Key('colorFormat'),
          segments: const [
            ButtonSegment(value: 'hex', label: Text('HEX')),
            ButtonSegment(value: 'rgb', label: Text('RGB')),
            ButtonSegment(value: 'hsl', label: Text('HSL')),
          ],
          selected: {fmt},
          showSelectedIcon: false,
          style: SegmentedButton.styleFrom(
            visualDensity: VisualDensity.compact,
            tapTargetSize: MaterialTapTargetSize.shrinkWrap,
            textStyle: const TextStyle(fontSize: 12),
          ),
          onSelectionChanged: (s) => _setFormat(s.first),
        ),
        const SizedBox(height: 8),
        SizedBox(
          width: isHex ? 150 : 190,
          child: TextField(
            key: const Key('colorHex'),
            controller: hex,
            focusNode: hexFocus,
            textCapitalization: isHex ? TextCapitalization.characters : TextCapitalization.none,
            autocorrect: false,
            enableSuggestions: false,
            maxLength: switch (fmt) {
              'rgb' => 15,
              'hsl' => 16,
              _ => 6,
            },
            textInputAction: TextInputAction.done,
            style: const TextStyle(fontSize: 14, fontFeatures: [FontFeature.tabularFigures()]),
            inputFormatters: switch (fmt) {
              'rgb' => [FilteringTextInputFormatter.allow(RegExp(r'[0-9, ]'))],
              'hsl' => [FilteringTextInputFormatter.allow(RegExp(r'[0-9, %]'))],
              _ => [FilteringTextInputFormatter.allow(RegExp('[0-9a-fA-F]')), _UpperCase()],
            },
            decoration: InputDecoration(
              isDense: true,
              counterText: '',
              prefixText: switch (fmt) {
                'rgb' => 'rgb ',
                'hsl' => 'hsl ',
                _ => '#',
              },
              contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              enabledBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: hexError ? cs.error : cs.outlineVariant),
              ),
              focusedBorder: OutlineInputBorder(
                borderRadius: BorderRadius.circular(12),
                borderSide: BorderSide(color: hexError ? cs.error : cs.primary, width: 1.5),
              ),
            ),
            onChanged: (t) => _applyText(t, submit: false),
            onSubmitted: (t) => _applyText(t, submit: true),
          ),
        ),
      ],
    );
  }
}

class _UpperCase extends TextInputFormatter {
  @override
  TextEditingValue formatEditUpdate(TextEditingValue old, TextEditingValue v) => v.copyWith(text: v.text.toUpperCase());
}

/// Rueda de color: anillo de tono y, adentro, el cuadrado de saturación y brillo (estilo Krita / GIMP). Lado: el ancho
/// disponible, hasta 260. El que empieza a arrastrar sobre el anillo mueve el tono y el que empieza en el cuadrado mueve
/// saturación y brillo, hasta soltar. Nunca scrollea el panel mientras se arrastra.
class ColorWheel extends StatelessWidget {
  final HSVColor hsv;
  final ValueChanged<HSVColor> onChanged;
  const ColorWheel({super.key, required this.hsv, required this.onChanged});

  static const maxSide = 260.0, ringWidth = 22.0, gap = 8.0, knob = 22.0;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, box) {
      final side = min(box.maxWidth.isFinite ? box.maxWidth : maxSide, maxSide);
      return Center(
        child: _Wheel(side: side, hsv: hsv, onChanged: onChanged),
      );
    },
  );
}

class _Wheel extends StatefulWidget {
  final double side;
  final HSVColor hsv;
  final ValueChanged<HSVColor> onChanged;
  const _Wheel({required this.side, required this.hsv, required this.onChanged});
  @override
  State<_Wheel> createState() => _WheelState();
}

enum _Zone { ring, square }

class _WheelState extends State<_Wheel> {
  _Zone? zone; // lo que se está arrastrando
  late HSVColor cur = widget.hsv; // durante el arrastre manda lo último, sin esperar la vuelta del padre

  double get side => widget.side;
  Offset get center => Offset(side / 2, side / 2);
  double get outer => side / 2;
  double get inner => outer - ColorWheel.ringWidth;

  /// Cuadrado inscripto en el círculo interior (con un respiro respecto del anillo).
  Rect get square {
    final half = (inner - ColorWheel.gap) / sqrt2;
    return Rect.fromCenter(center: center, width: half * 2, height: half * 2);
  }

  @override
  void didUpdateWidget(_Wheel old) {
    super.didUpdateWidget(old);
    cur = widget.hsv;
  }

  void _down(Offset p) {
    final d = (p - center).distance;
    zone = d >= inner - 4 ? _Zone.ring : _Zone.square;
    _at(p);
  }

  void _at(Offset p) {
    if (zone == _Zone.ring) {
      final a = atan2(p.dy - center.dy, p.dx - center.dx); // en pantalla crece hacia la derecha y abajo
      cur = cur.withHue((a * 180 / pi + 360) % 360);
    } else {
      final sq = square;
      cur = cur
          .withSaturation(((p.dx - sq.left) / sq.width).clamp(0.0, 1.0))
          .withValue(1 - ((p.dy - sq.top) / sq.height).clamp(0.0, 1.0));
    }
    widget.onChanged(cur);
  }

  @override
  Widget build(BuildContext context) {
    final sq = square;
    final hue = cur.hue * pi / 180;
    final ringMid = (outer + inner) / 2;
    final hueAt = center + Offset(cos(hue), sin(hue)) * ringMid;
    final sqAt = Offset(sq.left + cur.saturation * sq.width, sq.top + (1 - cur.value) * sq.height);
    // el recognizer "eager" gana la arena al instante: arrastrar acá nunca scrollea el panel
    return RawGestureDetector(
      gestures: {
        EagerGestureRecognizer: GestureRecognizerFactoryWithHandlers<EagerGestureRecognizer>(
          EagerGestureRecognizer.new,
          (_) {},
        ),
      },
      child: Listener(
        key: const Key('colorWheel'),
        onPointerDown: (e) => _down(e.localPosition),
        onPointerMove: (e) => _at(e.localPosition),
        onPointerUp: (_) => zone = null,
        onPointerCancel: (_) => zone = null,
        child: SizedBox(
          width: side,
          height: side,
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              Positioned.fill(
                child: CustomPaint(painter: _WheelPainter(cur.hue, sq, ringWidth: ColorWheel.ringWidth)),
              ),
              // marcas de las zonas (para ubicarlas): no reciben toques
              const Positioned.fill(
                key: Key('colorRing'),
                child: IgnorePointer(child: SizedBox.expand()),
              ),
              Positioned.fromRect(
                key: const Key('colorSquare'),
                rect: sq,
                child: const IgnorePointer(child: SizedBox.expand()),
              ),
              _knob(hueAt, HSVColor.fromAHSV(1, cur.hue, 1, 1).toColor()),
              _knob(sqAt, cur.toColor()),
            ],
          ),
        ),
      ),
    );
  }

  Widget _knob(Offset at, Color fill) => Positioned(
    left: at.dx - ColorWheel.knob / 2,
    top: at.dy - ColorWheel.knob / 2,
    child: IgnorePointer(
      child: Container(
        width: ColorWheel.knob,
        height: ColorWheel.knob,
        decoration: BoxDecoration(
          color: fill,
          shape: BoxShape.circle,
          border: Border.all(color: Colors.white, width: 3),
          boxShadow: const [BoxShadow(color: Color(0x55000000), blurRadius: 3, offset: Offset(0, 1))],
        ),
      ),
    ),
  );
}

class _WheelPainter extends CustomPainter {
  final double hue;
  final Rect square;
  final double ringWidth;
  _WheelPainter(this.hue, this.square, {required this.ringWidth});

  @override
  void paint(Canvas c, Size size) {
    final center = size.center(Offset.zero);
    final outer = size.width / 2;
    // anillo de tono: degradé en barrido desde las 3 en punto, en el sentido del reloj (como crece el ángulo en pantalla)
    final full = Rect.fromCircle(center: center, radius: outer);
    c.drawCircle(
      center,
      outer - ringWidth / 2,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = ringWidth
        ..isAntiAlias = true
        ..shader = SweepGradient(
          colors: [for (var h = 0; h <= 360; h += 30) HSVColor.fromAHSV(1, h.toDouble(), 1, 1).toColor()],
        ).createShader(full),
    );
    // cuadrado de saturación (izquierda a derecha, de blanco al tono) y brillo (arriba a abajo, a negro)
    final rr = RRect.fromRectAndRadius(square, const Radius.circular(8));
    c.save();
    c.clipRRect(rr);
    c.drawRect(
      square,
      Paint()
        ..shader = LinearGradient(colors: [Colors.white, HSVColor.fromAHSV(1, hue, 1, 1).toColor()])
            .createShader(square),
    );
    c.drawRect(
      square,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [Color(0x00000000), Colors.black],
        ).createShader(square),
    );
    c.restore();
    c.drawRRect(
      rr,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1
        ..color = const Color(0x22000000),
    );
  }

  @override
  bool shouldRepaint(_WheelPainter o) => o.hue != hue || o.square != square;
}
