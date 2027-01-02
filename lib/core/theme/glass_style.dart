import 'package:material_ui/material_ui.dart';

import 'appearance.dart';
import 'metrics.dart';

/// Radios del estilo cristal: paneles y ventanas, y controles (botones, píldoras, campos, segmentados, items).
const kGlassPanelRadius = 14.0;
const kGlassControlRadius = 9.0;

/// En escritorio, el radio del cristal ([desktop]); en la tablet, el de siempre ([touch]).
double desktopRadius(double touch, [double desktop = kGlassControlRadius]) => desktopUi ? desktop : touch;

/// Los colores del estilo cristal. Va como extensión del tema solo en escritorio.
class GlassStyle extends ThemeExtension<GlassStyle> {
  const GlassStyle({
    required this.base,
    required this.tint,
    required this.alpha,
    required this.edge,
    required this.shadow,
    required this.text,
    required this.muted,
    required this.divider,
    required this.track,
    required this.selected,
  });

  factory GlassStyle.of(Brightness brightness, [double transparency = Appearance.defaultTransparency]) {
    final dark = brightness == Brightness.dark;
    final text = dark ? const Color(0xFFECECEA) : const Color(0xFF1E1F22);
    return GlassStyle(
      base: dark ? const Color(0xFF191A1C) : const Color(0xFFE6E6E3),
      tint: dark ? const Color(0xFF26282E) : const Color(0xFFFFFFFF),
      alpha: 0.72 - 0.64 * transparency,
      edge: text.withValues(alpha: .11),
      shadow: dark ? const Color(0x80000000) : const Color(0x29282C37),
      text: text,
      muted: dark ? const Color(0xFFB4B5B2) : const Color(0xFF54565B),
      divider: text.withValues(alpha: .09),
      track: text.withValues(alpha: .06),
      selected: Colors.white.withValues(alpha: dark ? .14 : .95),
    );
  }

  /// La del tema; sin extensión (tests, Android), la de fábrica para el brillo actual.
  static GlassStyle from(BuildContext context) {
    final theme = Theme.of(context);
    return theme.extension<GlassStyle>() ?? GlassStyle.of(theme.brightness);
  }

  /// Fondo opaco debajo de las manchas.
  final Color base;

  /// Color del panel (sin transparencia) y cuánta opacidad tiene en su parte más clara.
  final Color tint;
  final double alpha;

  /// Borde fino de paneles y controles, y color de la sombra de lo que flota.
  final Color edge, shadow;

  final Color text, muted, divider;

  /// Fondo de un grupo de opciones y de la opción elegida.
  final Color track, selected;

  /// Relleno casi opaco: menús, diálogos y hojas, que van encima de otro contenido.
  Color get solid => Color.alphaBlend(tint.withValues(alpha: .94), base);

  /// Solo para menús emergentes y diálogos: los paneles y controles no llevan sombra.
  List<BoxShadow> get floatingShadow => [
    BoxShadow(color: shadow, blurRadius: 6, offset: const Offset(0, 2)),
    BoxShadow(color: shadow, blurRadius: 36, offset: const Offset(0, 14)),
  ];

  /// Relleno de los paneles.
  LinearGradient get fill => LinearGradient(
    begin: const Alignment(-.6, -1),
    end: const Alignment(.6, 1),
    colors: [_tint(alpha + .16), _tint(alpha), _tint(alpha + .05)],
    stops: const [0, .42, 1],
  );

  Color _tint(double a) => tint.withValues(alpha: a.clamp(0.0, 1.0));

  @override
  GlassStyle copyWith({double? alpha}) => GlassStyle(
    base: base,
    tint: tint,
    alpha: alpha ?? this.alpha,
    edge: edge,
    shadow: shadow,
    text: text,
    muted: muted,
    divider: divider,
    track: track,
    selected: selected,
  );

  @override
  GlassStyle lerp(GlassStyle? other, double t) {
    if (other == null) return this;
    Color c(Color a, Color b) => Color.lerp(a, b, t)!;
    return GlassStyle(
      base: c(base, other.base),
      tint: c(tint, other.tint),
      alpha: alpha + (other.alpha - alpha) * t,
      edge: c(edge, other.edge),
      shadow: c(shadow, other.shadow),
      text: c(text, other.text),
      muted: c(muted, other.muted),
      divider: c(divider, other.divider),
      track: c(track, other.track),
      selected: c(selected, other.selected),
    );
  }
}
