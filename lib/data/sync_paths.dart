/// Qué rutas (relativas a la carpeta de datos) se sincronizan, y cómo se reconocen. Son las mismas en el disco local y
/// en el remoto (`Vynote/` en Drive). Todo lo que viene del remoto se valida con esto antes de escribir: una ruta que
/// no encaja (con `..`, otra carpeta, nombres raros) se ignora.
library;

import '../core/domain/values.dart';

/// Estado de la sincronización (solo local, no se sube).
const kSyncStateFile = 'sync_state.json';

/// Caché del cifrado (ruta → hash del texto cifrado y del claro; solo local, no se sube). Ver encrypted_remote_store.dart.
const kSyncCryptoCacheFile = 'sync_crypto_cache.json';

bool _id(String s) => isSafeId(s);
bool _file(String s) => isSafeFileName(s);

enum SyncKind { indexFile, notebook, sheet, media, template, font }

final _fontFile = RegExp(r'^u-[0-9a-f]{16}\.(ttf|otf)$');

/// El tipo de la ruta [p], o null si no se sincroniza (`prefs.json`, temporales, `.roto`, rutas inválidas).
SyncKind? syncKind(String p) {
  if (p == 'index.json') return SyncKind.indexFile;
  final s = p.split('/');
  if (s.length == 3 && s[0] == 'notebooks' && _id(s[1]) && s[2] == 'notebook.json') return SyncKind.notebook;
  if (s.length == 4 && s[0] == 'notebooks' && _id(s[1]) && s[2] == 'sheets' && s[3].endsWith('.sheet')) {
    return _id(s[3].substring(0, s[3].length - 6)) ? SyncKind.sheet : null;
  }
  if (s.length == 2 && s[0] == 'media' && _file(s[1]) && !s[1].endsWith('.tmp') && !s[1].endsWith('.roto')) {
    return SyncKind.media;
  }
  if (s.length == 2 && s[0] == 'templates' && s[1].endsWith('.json') && _id(s[1].substring(0, s[1].length - 5))) {
    return SyncKind.template; // plantilla de hoja propia (ver io/templates.dart)
  }
  if (s.length == 2 && s[0] == 'fonts' && _fontFile.hasMatch(s[1])) return SyncKind.font; // fuente importada (ver data/font_library.dart)
  return null;
}

bool isSyncPath(String p) => syncKind(p) != null;

/// El id del cuaderno al que pertenece [p] (`notebooks/<id>/...`), o null.
String? notebookIdOf(String p) {
  final s = p.split('/');
  return s.length >= 3 && s[0] == 'notebooks' && isSyncPath(p) ? s[1] : null;
}

String fontPath(String fileName) => 'fonts/$fileName';
String templatePath(String id) => 'templates/$id.json';
String notebookJsonPath(String id) => 'notebooks/$id/notebook.json';
String sheetPath(String nbId, String sheetId) => 'notebooks/$nbId/sheets/$sheetId.sheet';

/// El id de la hoja de una ruta `.sheet`.
String sheetIdOf(String p) {
  final name = p.split('/').last;
  return name.substring(0, name.length - 6);
}
