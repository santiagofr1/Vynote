/// Fuentes que se pueden elegir para un tramo de texto: las cuatro de fábrica (van en assets/fonts) y las que el
/// usuario importa (ver data/font_library.dart). Puro: solo ids y nombres de familia.
library;

/// Fuente de fábrica: [id] es lo que se guarda en el texto, [family] el nombre en el pubspec, [name] el que se ve.
class BuiltinFont {
  final String id, family, name;
  const BuiltinFont(this.id, this.family, this.name);
}

const kBuiltinFonts = [
  BuiltinFont('legible', 'VyLegible', 'Atkinson Hyperlegible'),
  BuiltinFont('serif', 'VySerif', 'Lora'),
  BuiltinFont('mono', 'VyMono', 'JetBrains Mono'),
  BuiltinFont('hand', 'VyHand', 'Caveat'),
];

final _userId = RegExp(r'^u-[0-9a-f]{16}$');

/// El id es de una fuente importada (`u-` y 16 hexadecimales del sha256 del archivo).
bool isUserFontId(String id) => _userId.hasMatch(id);

BuiltinFont? builtinFont(String id) {
  for (final f in kBuiltinFonts) {
    if (f.id == id) return f;
  }
  return null;
}

/// Familia de Flutter de la fuente [id]: la del pubspec si es de fábrica; el propio id si es importada.
/// Si la familia no está cargada, Flutter usa la de siempre.
String fontFamilyOf(String id) => builtinFont(id)?.family ?? id;
