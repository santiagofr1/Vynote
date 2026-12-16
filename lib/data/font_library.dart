import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart' show FontLoader;

import '../core/domain/domain.dart';
import '../core/font_name.dart';
import '../core/log.dart';

/// Una fuente importada por el usuario: [id] es `u-` y 16 hexadecimales del sha256 del archivo (y el nombre de su
/// familia en Flutter), [name] el que se ve y [fileName] el archivo en `fonts/`.
class UserFont {
  final String id, name, fileName;
  const UserFont(this.id, this.name, this.fileName);
}

/// El archivo no es una fuente TTF u OTF que se pueda cargar (o es demasiado grande).
class FontImportException implements Exception {
  @override
  String toString() => 'FontImportException';
}

final _fontFileName = RegExp(r'^(u-[0-9a-f]{16})\.(ttf|otf)$');

/// Biblioteca de fuentes importadas: viven en `<datos>/fonts/<id>.(ttf|otf)` (se sincronizan y viajan en los `.vynote`)
/// y se registran en Flutter con su id como familia. Una sola para toda la app; los tests la reinician con [init].
class FontLibrary extends ChangeNotifier {
  static final instance = FontLibrary();

  /// Tamaño máximo de un archivo de fuente que se acepta.
  static const kMaxBytes = 20 * 1024 * 1024;

  Directory? _dir;
  final _loaded = <String, UserFont>{};

  /// Flutter no puede descargar una fuente ya registrada: lo que se cargó queda cargado mientras corre la app. Por eso se
  /// recuerda aparte qué ids ya se registraron, para no volver a cargarlos al reaparecer.
  final _registered = <String>{};

  Future<void> init(Directory dataDir) async {
    _dir = Directory('${dataDir.path}/fonts');
    _loaded.clear();
    await refresh();
  }

  /// Lista `fonts/`, carga las que falten y saca del mapa las que ya no están; avisa si algo cambió.
  Future<void> refresh() async {
    final dir = _dir;
    if (dir == null) return;
    var changed = false;
    final found = <String, File>{};
    if (await dir.exists()) {
      await for (final e in dir.list(followLinks: false)) {
        if (e is! File) continue;
        final m = _fontFileName.firstMatch(e.uri.pathSegments.last);
        if (m != null) found[m.group(1)!] = e;
      }
    }
    for (final id in _loaded.keys.toList()) {
      if (!found.containsKey(id)) {
        _loaded.remove(id);
        changed = true;
      }
    }
    for (final e in found.entries) {
      if (_loaded.containsKey(e.key)) continue;
      try {
        final bytes = await e.value.readAsBytes();
        if (fontKindOf(bytes) == null) {
          Log.w('fuentes', 'archivo de fuente inválido: ${e.value.path}');
          continue;
        }
        await _register(e.key, bytes);
        _loaded[e.key] = UserFont(e.key, fontFamilyName(bytes) ?? 'Fuente', e.value.uri.pathSegments.last);
        changed = true;
      } catch (err, st) {
        Log.w('fuentes', 'no se pudo cargar ${e.value.path}', err, st);
      }
    }
    if (changed) notifyListeners();
  }

  Future<void> _register(String id, Uint8List bytes) async {
    if (_registered.contains(id)) return;
    final loader = FontLoader(id)..addFont(Future.value(ByteData.sublistView(bytes)));
    await loader.load();
    _registered.add(id);
  }

  /// Valida, guarda y carga la fuente [bytes]; la misma fuente dos veces da el mismo id y un solo archivo.
  Future<UserFont> importBytes(Uint8List bytes) async {
    final dir = _dir;
    if (dir == null || bytes.length > kMaxBytes) throw FontImportException();
    final kind = fontKindOf(bytes);
    if (kind == null) throw FontImportException();
    final id = 'u-${sha256.convert(bytes).toString().substring(0, 16)}';
    final fileName = '$id.${kind.name}';
    final file = File('${dir.path}/$fileName');
    var wrote = false;
    try {
      await dir.create(recursive: true);
      if (!await file.exists()) {
        final tmp = File('${file.path}.tmp');
        await tmp.writeAsBytes(bytes, flush: true);
        await tmp.rename(file.path);
        wrote = true;
      }
      await _register(id, bytes);
    } catch (err, st) {
      Log.w('fuentes', 'no se pudo importar la fuente', err, st);
      if (wrote) {
        try {
          await file.delete();
        } catch (_) {
          // sin el archivo ya está; si no se pudo borrar, refresh lo rechaza igual
        }
      }
      throw FontImportException();
    }
    final font = UserFont(id, fontFamilyName(bytes) ?? 'Fuente', fileName);
    _loaded[id] = font;
    notifyListeners();
    return font;
  }

  Future<void> delete(String id) async {
    final dir = _dir;
    if (dir == null || !isUserFontId(id)) return;
    for (final ext in const ['ttf', 'otf']) {
      final f = File('${dir.path}/$id.$ext');
      if (await f.exists()) await f.delete();
    }
    if (_loaded.remove(id) != null) notifyListeners();
  }

  /// Las importadas, por nombre (sin distinguir mayúsculas).
  List<UserFont> get userFonts =>
      _loaded.values.toList()..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));

  /// De fábrica: siempre; importada: si está cargada.
  bool isAvailable(String id) => builtinFont(id) != null || _loaded.containsKey(id);
}
