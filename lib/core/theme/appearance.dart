/// Apariencia de la interfaz de escritorio: tema, fondo y cristal. Se guarda en prefs.json; la tablet no la usa.
library;

import 'package:material_ui/material_ui.dart';

/// Las paletas fijas del fondo, cada una con sus cuatro manchas: `(claro, oscuro)`.
const kBlobPalettes = <String, (List<Color>, List<Color>)>{
  'calma': (
    [Color(0xFFA9B6C8), Color(0xFFD3BFA8), Color(0xFFA8C2BA), Color(0xFFC3B6CC)],
    [Color(0xFF4A5A75), Color(0xFF6A5846), Color(0xFF3F625A), Color(0xFF57486A)],
  ),
  'mar': (
    [Color(0xFF5FA8D3), Color(0xFF62C3BD), Color(0xFF7D9BE0), Color(0xFF8FD0E0)],
    [Color(0xFF1F5F8B), Color(0xFF167A75), Color(0xFF33479A), Color(0xFF1D6F86)],
  ),
  'atardecer': (
    [Color(0xFFF0907A), Color(0xFFF2BC62), Color(0xFFD98AB8), Color(0xFFA996E0)],
    [Color(0xFF9C3F36), Color(0xFF9A6A1C), Color(0xFF8A2F68), Color(0xFF51399A)],
  ),
  'bosque': (
    [Color(0xFF79B56F), Color(0xFFB9C25E), Color(0xFF5FAE93), Color(0xFFC9A66E)],
    [Color(0xFF2F7038), Color(0xFF6B7420), Color(0xFF1C6B55), Color(0xFF74541F)],
  ),
  'gris': (
    [Color(0xFFA7A9AD), Color(0xFFC2C2C2), Color(0xFF96989C), Color(0xFFB4B4B6)],
    [Color(0xFF4A4B4E), Color(0xFF5A5A5A), Color(0xFF3C3D40), Color(0xFF505052)],
  ),
};

/// La paleta que va pasando sola por las fijas.
const kChangingPalette = 'cambiante';

/// Cada cuánto cambia de paleta [kChangingPalette].
const kPaletteStep = Duration(seconds: 9);

/// Las preferencias de apariencia (claves `uiTheme`, `uiPalette`, `uiGlass`, `uiMotion`). Avisa cuando cambian.
class Appearance extends ChangeNotifier {
  static const defaultPalette = 'calma';
  static const defaultTransparency = 0.7;

  static const _themes = {'system': ThemeMode.system, 'light': ThemeMode.light, 'dark': ThemeMode.dark};

  ThemeMode _themeMode = ThemeMode.system;
  String _palette = defaultPalette;
  double _transparency = defaultTransparency;
  bool _motion = false;

  ThemeMode get themeMode => _themeMode;
  set themeMode(ThemeMode v) {
    if (v == _themeMode) return;
    _themeMode = v;
    notifyListeners();
  }

  /// Una clave de [kBlobPalettes] o [kChangingPalette].
  String get palette => _palette;
  set palette(String v) {
    final n = _validPalette(v);
    if (n == _palette) return;
    _palette = n;
    notifyListeners();
  }

  /// De 0 (paneles casi opacos) a 1 (muy transparentes).
  double get transparency => _transparency;
  set transparency(double v) {
    final n = _validTransparency(v);
    if (n == _transparency) return;
    _transparency = n;
    notifyListeners();
  }

  /// Las manchas del fondo se mueven (apagado de fábrica: gasta menos batería).
  bool get motion => _motion;
  set motion(bool v) {
    if (v == _motion) return;
    _motion = v;
    notifyListeners();
  }

  static String _validPalette(Object? v) =>
      v is String && (v == kChangingPalette || kBlobPalettes.containsKey(v)) ? v : defaultPalette;

  static double _validTransparency(Object? v) =>
      v is num && v.isFinite ? v.toDouble().clamp(0.0, 1.0) : defaultTransparency;

  /// Lee las preferencias (null o inválidas: las de fábrica).
  void load(Map? prefs) {
    _themeMode = _themes[prefs?['uiTheme']] ?? ThemeMode.system;
    _palette = _validPalette(prefs?['uiPalette']);
    _transparency = _validTransparency(prefs?['uiGlass']);
    _motion = prefs?['uiMotion'] == true;
    notifyListeners();
  }

  Map<String, dynamic> toJson() => {
    'uiTheme': _themeMode.name,
    'uiPalette': _palette,
    'uiGlass': _transparency,
    'uiMotion': _motion,
  };
}

/// Pone la apariencia al alcance de las pantallas.
class AppearanceScope extends InheritedNotifier<Appearance> {
  const AppearanceScope({super.key, required Appearance appearance, required super.child})
    : super(notifier: appearance);

  /// La apariencia si hay un [AppearanceScope] arriba (null si no: los tests de pantallas sueltas).
  static Appearance? maybeOf(BuildContext context, {bool listen = false}) {
    final scope = listen
        ? context.dependOnInheritedWidgetOfExactType<AppearanceScope>()
        : context.getInheritedWidgetOfExactType<AppearanceScope>();
    return scope?.notifier;
  }
}
