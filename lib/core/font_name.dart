/// Lectura mínima de un archivo de fuente (sfnt): de qué tipo es y cómo se llama su familia. Puro, sin Flutter, y
/// nunca tira: un archivo roto o cortado da null.
library;

import 'dart:convert';
import 'dart:typed_data';

enum FontKind { ttf, otf }

/// Tipo del archivo de fuente según su cabecera: TrueType (`0x00010000` o `true`) u OpenType con contornos CFF
/// (`OTTO`). Todo lo demás (colecciones `ttcf`, WOFF/WOFF2, basura, menos de 12 bytes) es null: Flutter no lo carga.
FontKind? fontKindOf(Uint8List bytes) {
  if (bytes.length < 12) return null;
  final tag = (bytes[0] << 24) | (bytes[1] << 16) | (bytes[2] << 8) | bytes[3];
  if (tag == 0x00010000 || tag == 0x74727565) return FontKind.ttf; // 'true'
  if (tag == 0x4F54544F) return FontKind.otf; // 'OTTO'
  return null;
}

/// Nombre de la familia de la fuente: el nameID 16 (familia tipográfica) o, si no está, el 1; con la plataforma 3
/// (UTF-16BE) o, si no, la 1 (latin1). null si no se pudo leer.
String? fontFamilyName(Uint8List bytes) {
  try {
    if (fontKindOf(bytes) == null) return null;
    final d = ByteData.sublistView(bytes);
    final numTables = d.getUint16(4);
    int? nameOff, nameLen;
    for (var i = 0; i < numTables; i++) {
      final r = 12 + i * 16;
      if (r + 16 > bytes.length) return null;
      if (d.getUint32(r) == 0x6E616D65) {
        // 'name'
        nameOff = d.getUint32(r + 8);
        nameLen = d.getUint32(r + 12);
        break;
      }
    }
    if (nameOff == null || nameLen == null || nameOff + nameLen > bytes.length || nameLen < 6) return null;
    final count = d.getUint16(nameOff + 2);
    final strings = nameOff + d.getUint16(nameOff + 4);
    String? find(int nameId, int platform) {
      for (var i = 0; i < count; i++) {
        final r = nameOff! + 6 + i * 12;
        if (r + 12 > nameOff + nameLen!) return null;
        if (d.getUint16(r) != platform || d.getUint16(r + 6) != nameId) continue;
        final len = d.getUint16(r + 8), start = strings + d.getUint16(r + 10);
        if (len == 0 || start + len > bytes.length) continue;
        final raw = bytes.sublist(start, start + len);
        String s;
        if (platform == 3) {
          final units = <int>[for (var k = 0; k + 1 < raw.length; k += 2) (raw[k] << 8) | raw[k + 1]];
          s = String.fromCharCodes(units);
        } else {
          s = latin1.decode(raw);
        }
        s = s.trim();
        if (s.isNotEmpty) return s;
      }
      return null;
    }

    for (final id in const [16, 1]) {
      for (final platform in const [3, 1]) {
        final s = find(id, platform);
        if (s != null) return s;
      }
    }
    return null;
  } catch (_) {
    // dato roto o fuera de rango: sin nombre
    return null;
  }
}
