import 'dart:async';
import 'dart:convert';
import 'dart:developer' as developer;
import 'dart:io';
import 'dart:isolate';
import 'dart:math' show max, min;
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:path_provider/path_provider.dart';

import '../core/log.dart';
import '../core/trace.dart';
import '../domain/domain.dart';
import '../sync/sync_merge.dart';
import '../sync/sync_paths.dart';
import 'sheet_codec.dart';

/// Guarda todo en archivos (formato 3):
///   `<dir>/index.json`                              cuadernos (sin sus hojas)
///   `<dir>/prefs.json`                              herramientas elegidas
///   `<dir>/notebooks/<id>/notebook.json`            orden y datos de las hojas
///   `<dir>/notebooks/<id>/sheets/<hoja>.sheet`      contenido de cada hoja (binario, ver [encodeSheet])
///   `<dir>/media/`                                  imágenes y audios (compartidos)
/// Al guardar solo se escriben las hojas que cambiaron.
///
/// Carga perezosa: [openNotebook] lee solo las hojas cercanas a la que se ve; [loadSheets] / [unloadSheets] cargan y
/// sueltan hojas mientras se scrollea. REGLA DE ORO: una hoja sin cargar NUNCA se escribe (su archivo en disco es la
/// verdad), y una hoja solo se suelta si lo que hay en memoria es lo mismo que hay en disco (misma huella de contenido).
class Storage {
  /// [root]: carpeta propia (los tests usan una temporal para no tocar tus cuadernos)
  Storage({this.root});
  final Directory? root;

  /// Codificar y decodificar hojas en otro isolate. Solo los tests de widgets lo apagan
  /// (Isolate.run no anda dentro del reloj falso de testWidgets).
  static bool useIsolates = true;

  /// Cuántos isolates decodifican hojas a la vez en [loadSheets] (1 = uno solo, como antes). Y si arman las mallas de
  /// los trazos al decodificar (si no, se arman al primer dibujo). Los toca el benchmark de apertura (`test/data/open_bench_test.dart`).
  static int loadParallelism = 4;
  static bool meshesOnLoad = true;
  late final Directory dir;

  // lo último que hay en disco de cada cuaderno, para guardar solo lo que cambió
  final _disk = <String, _DiskState>{};
  final _queues = <String, _SaveQueue>{};

  /// Solo para los tests: se llama con (id del cuaderno, id de la hoja) cada vez que se escribe un `.sheet`.
  void Function(String nbId, String sheetId)? onSheetWrite;

  /// Se llama (con el id del cuaderno, o null si fue el índice) cuando terminó de guardar algo en disco: la
  /// sincronización lo usa para programar una subida pronto (ver SyncController.notifySaved).
  void Function(String? nbId)? onSaved;
  String? _lastIndexCloud; // el índice en forma de nube, como se guardó la última vez

  Future<void> init() async {
    dir = root ?? Directory('${(await _defaultBase()).path}/apuntes');
    await Directory('${dir.path}/notebooks').create(recursive: true);
    await Directory('${dir.path}/media').create(recursive: true);
  }

  /// En Android, la carpeta externa de la app (se puede respaldar por USB).
  static Future<Directory> _defaultBase() async {
    Directory? base;
    if (Platform.isAndroid) base = await getExternalStorageDirectory();
    return base ?? await getApplicationDocumentsDirectory();
  }

  /// El archivo de media [name]. Un nombre que no es de archivo suelto (con `..` o rutas: viene de un cuaderno importado o
  /// sincronizado) no sale de `media/`: da un archivo que no existe.
  File media(String name) => File('${dir.path}/media/${isSafeFileName(name) ? name : '.nombre-invalido'}');

  Future<String> addMedia(List<int> bytes, String ext) async {
    final name = '${newId('m')}.$ext';
    await _writeBytes(media(name), bytes); // temporal + rename: la sync nunca ve el archivo a medias
    return name;
  }

  Future<String> addMediaFile(File src, String ext) async {
    final name = '${newId('m')}.$ext';
    final tmp = '${media(name).path}.tmp'; // la sync ignora los .tmp: nunca ve la copia a medias
    await src.copy(tmp);
    await File(tmp).rename(media(name).path);
    return name;
  }

  File get indexFile => File('${dir.path}/index.json');
  File get _prefs => File('${dir.path}/prefs.json');
  Directory nbDir(String id) {
    if (!isSafeId(id)) throw ArgumentError('id de cuaderno no válido: $id');
    return Directory('${dir.path}/notebooks/$id');
  }

  File _nbFile(String id) => File('${nbDir(id).path}/notebook.json');
  Directory _sheetsDir(String id) => Directory('${nbDir(id).path}/sheets');
  File sheetFile(String nbId, String sheetId) {
    if (!isSafeId(sheetId)) throw ArgumentError('id de hoja no válido: $sheetId');
    return File('${_sheetsDir(nbId).path}/$sheetId.sheet');
  }

  // escrituras en curso por archivo: dos a la vez pisarían el mismo temporal
  final _writing = <String, Future<void>>{};

  /// Escribe a un temporal y renombra: si se corta a la mitad, el archivo viejo queda entero.
  /// Las escrituras al mismo archivo se hacen una después de la otra.
  Future<void> _writeBytes(File f, List<int> data) => _track(_writeBytesRaw(f, data));

  // escrituras en curso de todas las instancias: los tests esperan a que terminen antes de borrar su carpeta
  static final _inflight = <Future<void>>{};

  static Future<T> _track<T>(Future<T> f) {
    final v = f.then<void>((_) {}, onError: (_) {});
    _inflight.add(v);
    v.whenComplete(() => _inflight.remove(v));
    return f;
  }

  /// Espera (hasta ~5 s) a que terminen todas las escrituras en curso. Solo para tests.
  @visibleForTesting
  static Future<void> settleWrites() async {
    final end = DateTime.now().add(const Duration(seconds: 5));
    while (_inflight.isNotEmpty && DateTime.now().isBefore(end)) {
      // con tope: una escritura que nació en el reloj falso de un testWidgets no termina nunca fuera de él
      try {
        await Future.wait(_inflight.toList()).timeout(end.difference(DateTime.now()));
      } on TimeoutException {
        return;
      }
    }
  }

  /// [beforeRename]: se corre con el temporal ya escrito y ANTES de pisar el archivo (la copia de respaldo del índice).
  Future<void> _writeBytesRaw(File f, List<int> data, {Future<void> Function()? beforeRename}) {
    final prev = _writing[f.path] ?? Future.value();
    final run = prev.catchError((_) {}).then((_) async {
      await f.parent.create(recursive: true);
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsBytes(data, flush: true);
      if (beforeRename != null) await beforeRename();
      await tmp.rename(f.path);
    });
    _writing[f.path] = run;
    return run.whenComplete(() {
      if (identical(_writing[f.path], run)) _writing.remove(f.path);
    });
  }

  Future<void> _writeJson(File f, Object data) => _writeBytes(f, utf8.encode(jsonEncode(data)));

  // ================= índice =================
  File get indexBackup => File('${indexFile.path}.bak');

  /// El último índice conocido (para sacar el camino de carpetas de cada cuaderno al escribir su notebook.json).
  NotesIndex? _idx;

  /// Lee el índice.
  ///
  /// Si index.json no se puede leer se aparta como `.corrupto-*` y la biblioteca se rearma (ver [_recoverLibrary]): primero
  /// con la copia de respaldo `index.json.bak`, y si tampoco sirve, con los notebook.json de los cuadernos que hay en disco.
  /// El cuaderno de ejemplo solo se crea si no hay ningún cuaderno en disco. [recoveredName]: nombre de un cuaderno
  /// recuperado que perdió el suyo (traducido por quien llama; [n] cuenta desde 1).
  Future<NotesIndex> loadIndex({String sampleName = 'Mi cuaderno', String Function(int n)? recoveredName}) async {
    Map? j;
    try {
      final text = await indexFile.readAsString();
      j = jsonDecode(text) as Map;
      _lastIndexCloud = _cloudIndexKey(text);
    } catch (_) {
      // index.json no está o no se puede leer: se recupera abajo
      if (await indexFile.exists()) {
        // ilegible: se guarda aparte en vez de pisarlo con el cuaderno de ejemplo
        await indexFile.rename('${indexFile.path}.corrupto-${DateTime.now().millisecondsSinceEpoch}');
      }
    }
    if (j == null) {
      final idx = await _recoverLibrary(recoveredName ?? (n) => 'Cuaderno recuperado $n');
      if (idx.notebooks.isEmpty) {
        // primera vez (nada en disco): cuaderno de ejemplo
        final nb = Notebook.create(sampleName);
        idx.notebooks.add(nb);
        idx.last = nb.id;
        await saveNotebook(NotebookDoc(nb));
      } else {
        for (final nb in idx.notebooks) {
          await _readSheetList(nb);
        }
      }
      await saveIndex(idx);
      return idx;
    }
    final fmt = j['format'];
    var future = false;
    if (fmt is int && fmt > Notebook.kFormat) {
      // De una versión más nueva de la app: se lee lo que
      // se entiende, los archivos de los cuadernos no se tocan, y se deja una copia del índice por si esta versión lo pisa.
      future = true;
      final keep = File('${indexFile.path}.formato-$fmt');
      if (!await keep.exists()) await indexFile.copy(keep.path);
    }
    final idx = NotesIndex.fromJson(j);
    for (final nb in idx.notebooks) {
      await _readSheetList(nb);
    }
    _idx = idx;
    if (!future) {
      unawaited(_syncMetas(idx, onlyMissing: true)); // los cuadernos viejos (sin copia de sus datos) la reciben acá
    }
    return idx;
  }

  /// El índice en forma de nube y sin `rev` (que sube en cada guardado): sirve para saber si cambió algo que se sincroniza.
  static String _cloudIndexKey(String text) {
    final j = jsonDecode(normalizeIndex(text));
    if (j is Map) j.remove('rev');
    return jsonEncode(j);
  }

  Future<void> saveIndex(NotesIndex idx) {
    idx.rev++;
    _idx = idx;
    final data = jsonEncode(idx.toJson());
    // solo avisa si cambió algo que se sincroniza (abrir un cuaderno cambia `last`, que no se sube); sin dato previo, avisa
    final cloud = _cloudIndexKey(data);
    final changed = cloud != _lastIndexCloud;
    _lastIndexCloud = cloud;
    final w = _writeIndexBytes(utf8.encode(data));
    unawaited(
      _track(w.then((_) => _syncMetas(idx), onError: (_) {})),
    ); // la copia en cada notebook.json no hace esperar a quien guarda
    return changed ? w.then((_) => onSaved?.call(null)) : w;
  }

  /// Escribe index.json; la versión buena que había pasa a `index.json.bak` justo antes (si la que había no sirve, el
  /// respaldo anterior se queda). Un solo archivo chico de más por guardado.
  Future<void> _writeIndexBytes(List<int> data) =>
      _track(_writeBytesRaw(indexFile, data, beforeRename: _rotateIndexBackup));

  Future<void> _rotateIndexBackup() async {
    // síncrono a propósito: es un archivo chico y así no suma esperas al guardado
    try {
      final bytes = indexFile.readAsBytesSync();
      if (_validIndexBackup(jsonDecode(utf8.decode(bytes)))) {
        final tmp = File('${indexBackup.path}.tmp');
        tmp.writeAsBytesSync(bytes, flush: true);
        tmp.renameSync(indexBackup.path);
      }
    } catch (_) {
      // no había índice, o no sirve: el respaldo que hay se queda
    }
  }

  static bool _validIndexBackup(Object? j) => j is Map && j['format'] == Notebook.kFormat && j['notebooks'] is List;

  // ---- los datos del cuaderno dentro de su notebook.json ----
  // El índice guarda el nombre, la carpeta, el PIN y los ajustes de cada cuaderno; si se pierde, sin copia esos datos se
  // pierden. Por eso cada notebook.json lleva también `meta` (ver [Notebook.metaJson]), siempre igual a lo que dice el índice.

  /// Lo último que se sabe que hay en el `meta` del notebook.json de cada cuaderno (para no releerlo en cada guardado).
  final _metaDone = <String, String>{};

  List<Map<String, String>> _folderPath(Notebook nb, NotesIndex? idx) {
    final out = <Map<String, String>>[];
    final seen = <String>{};
    var f = idx?.folderById(nb.folder);
    while (f != null && seen.add(f.id)) {
      out.insert(0, {'id': f.id, 'name': f.name});
      f = idx?.folderById(f.parent);
    }
    return out;
  }

  Map<String, dynamic> _metaOf(Notebook nb, [NotesIndex? idx]) => nb.metaJson(_folderPath(nb, idx ?? _idx));

  /// Lo que se escribe en notebook.json: [Notebook.sheetsJson] más los datos del cuaderno (el `.vynote` NO los lleva: ahí
  /// el PIN y la carpeta no tienen que viajar).
  Map<String, dynamic> _diskJson(Notebook nb) => {...nb.sheetsJson(), 'meta': _metaOf(nb)};

  /// Deja el `meta` de cada notebook.json igual a lo que dice [idx]. Solo toca el archivo si cambió (y nunca uno roto).
  /// [onlyMissing]: al leer el índice solo se completan los que no la tienen (los demás los actualiza quien guarda el índice).
  Future<void> _syncMetas(NotesIndex idx, {bool onlyMissing = false}) {
    final job = _track(() async {
      for (final nb in List.of(idx.notebooks)) {
        try {
          await _syncMeta(nb, idx, onlyMissing: onlyMissing);
        } catch (e, st) {
          Log.w('storage', 'no se pudo actualizar la copia de metadatos del cuaderno ${nb.id}', e, st);
          // un cuaderno que no se pudo actualizar no frena a los demás: se reintenta en el próximo guardado
        }
      }
    }());
    _metaJobs.add(job);
    return job.whenComplete(() => _metaJobs.remove(job));
  }

  final _metaJobs = <Future<void>>{}; // actualizaciones de notebook.json en curso (borrar un cuaderno las espera)

  Future<void> _syncMeta(Notebook nb, NotesIndex idx, {bool onlyMissing = false}) async {
    final meta = _metaOf(nb, idx), enc = jsonEncode(meta);
    if (_metaDone[nb.id] == enc) return;
    final f = _nbFile(nb.id);
    while (true) {
      await _idle(nb.id);
      final w = _writing[f.path];
      if (w != null) {
        await w.catchError((_) {});
        continue;
      }
      // desde acá hasta encolar la escritura no hay ningún await: ningún guardado se cuela con hojas más nuevas
      if (!f.existsSync()) return;
      final Map j;
      try {
        j = jsonDecode(f.readAsStringSync()) as Map;
      } catch (_) {
        return; // roto: lo maneja _readSheetList
      }
      if (j['sheets'] is! List) return;
      if (onlyMissing && j['meta'] != null) return; // leer el índice no reescribe lo que ya tiene su copia
      if (j['meta'] != null && jsonEncode(j['meta']) == enc) {
        _metaDone[nb.id] = enc;
        return;
      }
      j['meta'] = meta;
      final write = _writeBytes(f, utf8.encode(jsonEncode(j)));
      final st = _disk[nb.id];
      if (st != null && st.meta.isNotEmpty) {
        try {
          st.meta = jsonEncode(
            (jsonDecode(st.meta) as Map)..['meta'] = meta,
          ); // lo que se recuerda de disco sigue siendo cierto
        } catch (_) {
          // si el meta recordado está roto, se vuelve a escribir entero
        }
      }
      await write;
      _metaDone[nb.id] = enc;
      return;
    }
  }

  // ---- recuperar la biblioteca ----
  /// Rearma el índice cuando index.json no se pudo leer: parte de `index.json.bak` si sirve (si no, lo aparta como
  /// `.bak.corrupto-*`) y le suma lo que dice cada `notebooks/<id>/notebook.json`: el `meta` de un cuaderno (que es de
  /// lo último que se guardó) pisa lo del respaldo, y un cuaderno que está en disco y no en el respaldo se agrega. Un
  /// cuaderno del respaldo sin archivos en disco se descarta (se borró). Las carpetas se recrean con el camino de cada
  /// cuaderno; si una no se puede reconstruir, el cuaderno queda en el inicio. NUNCA se borra nada.
  /// Solo se hace con el índice roto: con uno legible, un cuaderno que falta en el índice puede ser uno que se borró
  /// (acá o en otro dispositivo) y cuyos archivos todavía no se limpiaron: no hay que resucitarlo.
  Future<NotesIndex> _recoverLibrary(String Function(int n) recoveredName) async {
    var idx = NotesIndex();
    final bak = indexBackup;
    if (await bak.exists()) {
      try {
        final j = jsonDecode(await bak.readAsString());
        if (!_validIndexBackup(j)) throw const FormatException('respaldo no válido');
        idx = NotesIndex.fromJson(j as Map);
      } catch (e, st) {
        Log.w('storage', 'el respaldo del índice no sirve: se aparta', e, st);
        await bak.rename('${bak.path}.corrupto-${DateTime.now().millisecondsSinceEpoch}');
      }
    }
    // lo que hay en disco: id → su notebook.json (null si no se puede leer pero tiene hojas)
    final found = <String, Map?>{};
    final root = Directory('${dir.path}/notebooks');
    if (await root.exists()) {
      await for (final d in root.list(followLinks: false)) {
        final id = d.uri.pathSegments.where((p) => p.isNotEmpty).last;
        if (d is! Directory || !isSafeId(id)) continue;
        Map? j;
        try {
          final m = jsonDecode(await File('${d.path}/notebook.json').readAsString());
          if (m is Map && m['sheets'] is List) j = m;
        } catch (_) {
          // notebook.json ilegible: se rearma con las hojas que haya en disco
        }
        var hasSheets = false;
        final sd = Directory('${d.path}/sheets');
        if (j == null && await sd.exists()) {
          hasSheets = await sd.list().any((e) => e is File && e.path.endsWith('.sheet'));
        }
        if (j != null || hasSheets) found[id] = j;
      }
    }
    idx.notebooks.removeWhere((n) => !found.containsKey(n.id)); // sin archivos: se borró
    final ids = found.keys.toList()..sort();
    int updatedOf(String id) => jsonInt((found[id]?['meta'] as Map?)?['updated']);
    // los más viejos primero: si dos cuadernos no coinciden en el nombre de una carpeta, gana el más reciente
    ids.sort((a, b) => updatedOf(a) != updatedOf(b) ? updatedOf(a).compareTo(updatedOf(b)) : a.compareTo(b));
    var unnamed = 0;
    final fresh = <Notebook>[];
    for (final id in ids) {
      final meta = found[id]?['meta'];
      final have = idx.notebooks.where((n) => n.id == id).firstOrNull;
      var nb = meta is Map ? Notebook.fromMeta(id, meta) : null;
      if (nb != null && have != null) nb.last = have.last;
      nb ??= have;
      if (nb == null) {
        nb = Notebook(id, '');
        fresh.add(nb);
      } else if (have == null) {
        fresh.add(nb);
      } else {
        idx.notebooks[idx.notebooks.indexOf(have)] = nb;
      }
      // las carpetas: el camino de la copia pisa lo que diga el respaldo (es más nuevo)
      final path = meta is Map ? meta['folderPath'] : null;
      if (path is List &&
          path.isNotEmpty &&
          path.every((e) => e is Map && e['id'] is String && (e['id'] as String).isNotEmpty && e['name'] is String)) {
        String? parent;
        for (final e in path.cast<Map>()) {
          final fid = e['id'] as String;
          final f = idx.folderById(fid);
          if (f == null) {
            idx.folders.add(Folder(fid, e['name'] as String, parent: parent));
          } else {
            f
              ..name = e['name'] as String
              ..parent = parent;
          }
          parent = fid;
        }
        nb.folder = parent;
      }
    }
    // los que perdieron el nombre (sin meta ni respaldo) se numeran en el orden de sus carpetas, no de su fecha
    for (final id in found.keys.toList()..sort()) {
      final nb = idx.notebooks.followedBy(fresh).where((n) => n.id == id).firstOrNull;
      if (nb != null && nb.name.isEmpty) nb.name = recoveredName(++unnamed);
    }
    for (final nb in fresh.reversed) {
      if (!idx.notebooks.contains(nb)) idx.notebooks.insert(0, nb); // lo más reciente arriba
    }
    idx.repairFolders(); // una carpeta que no se pudo reconstruir deja al cuaderno en el inicio
    if (idx.notebooks.every((n) => n.id != idx.last)) idx.last = idx.notebooks.isEmpty ? null : idx.notebooks.first.id;
    return idx;
  }

  /// Completa [nb] (secciones y hojas) con lo que dice su notebook.json (vacío si falta o está roto). [nb].sheets queda con
  /// las hojas de la sección activa y [nb].otherSheets con las demás.
  Future<void> _readSheetList(Notebook nb) async {
    nb.clearSheets();
    final f = _nbFile(nb.id);
    var damaged = false;
    if (await f.exists()) {
      try {
        nb.loadSheetsJson(jsonDecode(await f.readAsString()) as Map);
      } catch (e, st) {
        Log.w('storage', 'notebook.json de ${nb.id} dañado: se rearman las hojas', e, st);
        nb.clearSheets();
        damaged = true;
      }
    }
    // notebook.json roto (o sin ninguna hoja pero con archivos de hojas): NUNCA se toma por "cuaderno vacío" (el barrido de
    // `_sweep` borraría todas las hojas). Se aparta una copia del roto y la lista se arma con los `.sheet` que hay.
    if (nb.allSheets.isEmpty) await _rebuildSheetList(nb, apart: damaged);
  }

  /// Arma la lista de hojas de [nb] con los archivos de `sheets/` (más viejos primero: es lo más parecido al orden de
  /// creación). Se pierden títulos, fondos y secciones de las hojas, no su contenido. [apart]: aparta el notebook.json roto.
  Future<void> _rebuildSheetList(Notebook nb, {required bool apart}) async {
    final d = _sheetsDir(nb.id);
    final found = <(DateTime, String)>[];
    if (await d.exists()) {
      await for (final e in d.list(followLinks: false)) {
        final name = e.uri.pathSegments.last;
        if (e is File && name.endsWith('.sheet') && isSafeId(name.substring(0, name.length - 6))) {
          found.add(((await e.stat()).modified, name.substring(0, name.length - 6)));
        }
      }
    }
    if (apart) {
      final f = _nbFile(nb.id);
      await f.rename('${f.path}.corrupto-${DateTime.now().millisecondsSinceEpoch}');
    }
    if (found.isEmpty) return;
    found.sort((a, b) => a.$1 != b.$1 ? a.$1.compareTo(b.$1) : a.$2.compareTo(b.$2));
    for (final (_, id) in found) {
      nb.sheets.add(SheetMeta(id, bg: nb.bg, paper: nb.paper, spacing: nb.spacing, size: nb.size, section: nb.active));
    }
  }

  // ================= cuadernos =================
  /// Lee todas las hojas de la sección activa del cuaderno (decodificadas en otro isolate): todas quedan cargadas.
  /// Las de las otras secciones no se leen. Para los tests; la app abre con [openNotebook].
  /// Una hoja que falta o está rota queda vacía; la rota se aparta como `.roto` para no pisarla.
  Future<NotebookDoc> loadNotebook(Notebook nb) async {
    if (nb.sheets.isEmpty) await _readSheetList(nb);
    return openNotebook(nb, radius: nb.sheets.length, meshAll: true);
  }

  /// Abre el cuaderno leyendo notebook.json y SOLO las hojas de [around] - [radius] a [around] + [radius]
  /// (con [radius] negativo no carga ninguna). Las demás quedan sin cargar: se piden con [loadSheets]. La hoja [around] llega
  /// con las mallas de sus trazos armadas; las de las vecinas se arman enseguida en segundo plano ([meshesIdle]), salvo
  /// con [meshAll] (todas antes de devolver).
  ///
  /// Abre la sección activa de [nb]; las hojas de las otras secciones solo figuran en `onDisk` (para que ni el guardado
  /// ni la limpieza las tomen por sobrantes): sus archivos no se tocan.
  Future<NotebookDoc> openNotebook(Notebook nb, {int around = 0, int radius = 2, bool meshAll = false}) async {
    if (nb.sheets.isEmpty) await _readSheetList(nb);
    final onDisk = {for (final s in nb.allSheets) s.id};
    final doc = NotebookDoc.lazy(nb);
    // los hashes de las hojas sin cargar son desconocidos: no se tocan hasta leerlas
    _disk[nb.id] = _DiskState({}, jsonEncode(_diskJson(nb)), onDisk);
    final n = nb.sheets.length;
    if (radius >= 0 && n > 0) {
      final from = (around - radius).clamp(0, n - 1), to = (around + radius).clamp(0, n - 1);
      // la hoja inicial llega con las mallas armadas; las vecinas se arman enseguida, en segundo plano
      await loadSheets(doc, [
        for (var k = from; k <= to; k++) nb.sheets[k].id,
      ], meshFirst: meshAll ? null : {nb.sheets[around.clamp(0, n - 1)].id});
    }
    await _sweep(nb);
    return doc;
  }

  /// Pasa el cuaderno a la sección [id]: espera el guardado en curso, la activa y reabre (con la última hoja vista de
  /// esa sección). Quien llama tiene que haber guardado lo pendiente y soltado el documento viejo (que ya no vale).
  /// Escribe enseguida `notebook.json` (la sección activa se recuerda) y las hojas nuevas que hagan falta (una sección
  /// recién creada). Si falla, vuelve a la sección anterior y relanza el error.
  Future<NotebookDoc> openSection(Notebook nb, String id) async {
    await _idle(nb.id);
    final prev = nb.active;
    try {
      nb.activate(id);
      final doc = await openNotebook(nb, around: nb.last);
      _disk[nb.id]!.meta = ''; // lo que se recuerda de disco ya no es el notebook.json: se vuelve a escribir
      await saveNotebook(doc);
      return doc;
    } catch (_) {
      nb.activate(prev);
      rethrow;
    }
  }

  /// Carga de disco las hojas [ids] que no estén cargadas (leyendo y decodificando en otro isolate) y las pone en [doc].
  /// Devuelve los ids que cargó. Si falla la lectura no se carga NINGUNA (y se lanza el error): una hoja sin cargar
  /// no se pisa, pero una hoja "cargada vacía" por un error de lectura sí se guardaría vacía.
  ///
  /// [meshFirst]: si se da, solo las mallas de esas hojas se arman antes de devolver (llegan con la hoja); las de las
  /// demás se arman después en otros isolates ([_meshLater]) sin hacer esperar a quien llama. Si no, todas van con la hoja.
  Future<List<String>> loadSheets(NotebookDoc doc, Iterable<String> ids, {Set<String>? meshFirst}) async {
    final nb = doc.nb;
    final want = [
      for (final id in ids.toSet())
        if (!doc.isLoaded(id) && doc.indexOfSheet(id) >= 0) id,
    ];
    if (want.isEmpty) return [];
    final raw = <Uint8List?>[];
    final tRead = developer.TimelineTask()..start('ON loadSheets leer disco', arguments: {'hojas': want.length});
    try {
      for (final id in want) {
        final f = sheetFile(nb.id, id);
        raw.add(await f.exists() ? await f.readAsBytes() : null);
      }
    } catch (_) {
      if (want.every((id) => doc.indexOfSheet(id) < 0)) return []; // se borraron mientras tanto
      rethrow;
    } finally {
      tRead.finish();
    }
    final tDec = developer.TimelineTask()
      ..start('ON loadSheets decodificar (isolate)', arguments: {'hojas': want.length});
    final List<(SheetContent, String)?> decoded;
    try {
      decoded = await _decodeDigestInIsolate(raw, [
        for (final id in want) Storage.meshesOnLoad && (meshFirst?.contains(id) ?? true),
      ]);
    } finally {
      tDec.finish();
    }
    final state = _disk.putIfAbsent(nb.id, () => _DiskState({}, '', {for (final s in nb.allSheets) s.id}));
    final done = <String>[];
    final later = <Stroke>[];
    for (var i = 0; i < want.length; i++) {
      final id = want[i];
      if (doc.isLoaded(id) || doc.indexOfSheet(id) < 0) continue; // otro la cargó, o se borró: no se pisa nada
      final c = decoded[i]?.$1;
      if (c == null && raw[i] != null) {
        final f = sheetFile(nb.id, id);
        if (await f.exists()) await f.rename('${f.path}.roto');
      }
      if (doc.isLoaded(id) || doc.indexOfSheet(id) < 0) continue; // (el rename esperó)
      if (doc.attachSheet(id, c ?? SheetContent())) {
        if (c != null) {
          state.hashes[id] = _hash(raw[i]!);
          state.digests[id] = decoded[i]!.$2;
        }
        done.add(id);
        if (c != null && Storage.meshesOnLoad && meshFirst != null && !meshFirst.contains(id)) later.addAll(c.strokes);
      }
    }
    if (later.isNotEmpty) {
      final f = _meshLater(later);
      _meshJobs.add(f);
      unawaited(f.whenComplete(() => _meshJobs.remove(f)));
    }
    return done;
  }

  final _meshJobs = <Future<void>>[];

  /// Se completa cuando terminaron las mallas que se están armando en segundo plano (para los tests).
  Future<void> get meshesIdle async {
    while (_meshJobs.isNotEmpty) {
      await Future.wait(List.of(_meshJobs));
    }
  }

  /// Arma en otros isolates las mallas de [strokes] que todavía no tienen (hojas vecinas de la inicial). Si mientras
  /// tanto el trazo cambió (otra [Stroke.meshGen]) o ya se armó la malla (el painter la arma al primer dibujo), el
  /// resultado se descarta. Los errores se ignoran: la malla se arma al primer dibujo, como siempre.
  Future<void> _meshLater(List<Stroke> strokes) async {
    final todo = [
      for (final s in strokes)
        if (s.mesh == null) s,
    ];
    if (todo.isEmpty) return;
    final par = Storage.useIsolates ? min(Storage.loadParallelism, (todo.length / 8).ceil()) : 1;
    final gens = [for (final s in todo) s.meshGen];
    final feather = meshFeather;
    // solo valores (no los Stroke, que arrastran a la UI): [k, c, w, o, copia de los puntos]
    final specs = [for (final s in todo) (s.id, s.k, s.c, s.w, s.o, List<double>.of(s.pts), s.pp)];
    final groups = <List<int>>[
      for (var g = 0; g < max(1, par); g++) [for (var i = g; i < todo.length; i += max(1, par)) i],
    ];
    try {
      final parts = await Future.wait([
        for (final g in groups) _meshSpecs([for (final i in g) specs[i]], feather),
      ]);
      for (var gi = 0; gi < groups.length; gi++) {
        for (var j = 0; j < groups[gi].length; j++) {
          final i = groups[gi][j], s = todo[i], m = parts[gi][j];
          if (m != null && s.mesh == null && s.meshGen == gens[i]) s.mesh = m;
        }
      }
    } catch (e) {
      Log.w('storage', 'no se pudieron armar las mallas vecinas', e);
    }
  }

  /// Suelta de memoria las hojas [ids] cargadas. Solo suelta una hoja si TODO esto se cumple:
  /// no hay un guardado en curso, no tiene cambios sin guardar, se conoce su archivo en disco, [canUnload] lo permite
  /// y el contenido en memoria tiene la misma huella ([sheetDigest]) que el archivo (si no, se la marca sucia para que se guarde:
  /// va en [healed], hay que pedir un guardado). Lo que no se suelta queda cargado.
  Future<({List<String> unloaded, List<String> healed})> unloadSheets(
    NotebookDoc doc,
    Iterable<String> ids, {
    bool Function(String id)? canUnload,
  }) async {
    final nb = doc.nb;
    final unloaded = <String>[], healed = <String>[];
    await _idle(nb.id);
    final state = _disk[nb.id];
    bool ok(String id) =>
        doc.isLoaded(id) &&
        !doc.isSheetDirty(id) &&
        state != null &&
        state.hashes.containsKey(id) &&
        state.digests.containsKey(id) &&
        (canUnload?.call(id) ?? true);
    final cand = [
      for (final id in ids.toSet())
        if (ok(id)) id,
    ];
    if (state == null || cand.isEmpty) return (unloaded: unloaded, healed: healed);
    final contents = trace('ON unloadSheets splitSheets', () => doc.splitSheets(cand.toSet()));
    final tDig = developer.TimelineTask()..start('ON unloadSheets huella (isolate)', arguments: {'hojas': cand.length});
    final List<String> digests;
    try {
      digests = await _digestInIsolate([for (final id in cand) contents[id]!]);
    } finally {
      tDig.finish();
    }
    for (var i = 0; i < cand.length; i++) {
      final id = cand[i];
      // desde acá todo es sincrónico: lo que se chequea es lo que vale al soltar
      if (_queues[nb.id]?.running != null) continue; // empezó un guardado mientras se codificaba: otra vez será
      if (!ok(id)) continue;
      if (state.digests[id] != digests[i]) {
        Log.w('storage', 'la hoja $id en memoria no es igual a su archivo: se marca para guardar y no se suelta');
        doc.markDirtySheet(doc.indexOfSheet(id));
        healed.add(id);
        continue;
      }
      if (doc.detachSheet(id)) unloaded.add(id);
    }
    return (unloaded: unloaded, healed: healed);
  }

  /// Espera a que no haya ningún guardado en curso de ese cuaderno.
  Future<void> _idle(String nbId) async {
    while (true) {
      final r = _queues[nbId]?.running;
      if (r == null) return;
      try {
        await r;
      } catch (_) {
        // el error de esa escritura ya le llegó a quien la pidió
      }
    }
  }

  /// Copia los archivos de las hojas de [src] a [copy] (con sus mismas hojas y ids) sin cargar nada.
  Future<void> copyNotebookFiles(Notebook src, Notebook copy) async {
    await _idle(src.id);
    if (src.sheets.isEmpty) await _readSheetList(src);
    for (final m in src.allSheets) {
      final from = sheetFile(src.id, m.id);
      if (!await from.exists()) continue;
      final to = sheetFile(copy.id, m.id);
      await to.parent.create(recursive: true);
      final tmp = File('${to.path}.tmp');
      await from.copy(tmp.path);
      await tmp.rename(to.path);
    }
    await _writeJson(_nbFile(copy.id), _diskJson(copy));
  }

  /// Espera a que termine el guardado en curso de [nbId] (para leer sus archivos al exportar).
  Future<void> settle(String nbId) => _idle(nbId);

  /// Escribe en disco un cuaderno que viene de afuera (importar un `.vynote`): los archivos de las hojas tal cual
  /// ([sheetFiles]: id de hoja → bytes) y su notebook.json. Si algo falla borra lo escrito.
  Future<void> writeImportedNotebook(Notebook nb, Map<String, Uint8List> sheetFiles) async {
    try {
      for (final e in sheetFiles.entries) {
        await _writeBytes(sheetFile(nb.id, e.key), e.value);
      }
      await _writeJson(_nbFile(nb.id), _diskJson(nb));
    } catch (_) {
      await removeNotebookFiles(nb.id);
      rethrow;
    }
  }

  /// El contenido de la hoja [m] leído de disco, sin tocar ningún documento (vacío si falta o está rota).
  Future<SheetContent> readSheetContent(Notebook nb, SheetMeta m) async {
    final f = sheetFile(nb.id, m.id);
    if (!await f.exists()) return SheetContent();
    return (await _decodeInIsolate([await f.readAsBytes()])).single ?? SheetContent();
  }

  /// Los textos y notas de la hoja [m] leyéndola de disco (en otro isolate), sin dejarla en memoria. Para buscar
  /// en las hojas sin cargar. `y` es local a la hoja.
  Future<List<SheetText>> readSheetTexts(Notebook nb, SheetMeta m) async {
    final f = sheetFile(nb.id, m.id);
    if (!await f.exists()) return [];
    final bytes = await f.readAsBytes();
    return _compute(() => _textsOf(bytes));
  }

  /// Una sola hoja (miniatura de la biblioteca), sin tocar el resto del cuaderno.
  Future<NotebookDoc?> loadSheetDoc(Notebook nb, int index) async {
    if (index < 0 || index >= nb.sheets.length) return null;
    final meta = nb.sheets[index];
    try {
      final bytes = await sheetFile(nb.id, meta.id).readAsBytes();
      return NotebookDoc.single(meta, (await _decodeInIsolate([bytes])).single ?? SheetContent());
    } catch (e, st) {
      Log.w('storage', 'no se pudo leer la hoja ${meta.id}: se muestra vacía', e, st);
      return NotebookDoc.single(meta, SheetContent());
    }
  }

  /// Guarda el cuaderno: codifica en otro isolate SOLO las hojas sucias (ver [NotebookDoc.takeDirty]) y escribe
  /// las que cambiaron (más notebook.json si cambió algún dato de las hojas). Los guardados de un mismo cuaderno
  /// se hacen de a uno; si llegan varios mientras se guarda, se juntan en uno solo.
  Future<void> saveNotebook(NotebookDoc doc) {
    final q = _queues.putIfAbsent(doc.id, _SaveQueue.new);
    if (q.running == null) return q.running = _drain(doc, q);
    q.waiting = doc;
    return (q.waiters ??= Completer<void>()).future;
  }

  Future<void> _drain(NotebookDoc doc, _SaveQueue q) async {
    try {
      await _saveNow(doc);
    } catch (e, st) {
      final w = q.waiters;
      q.waiters = null;
      q.waiting = null;
      q.running = null;
      w?.completeError(e, st);
      rethrow;
    }
    final next = q.waiting, w = q.waiters;
    q.waiting = null;
    q.waiters = null;
    if (next == null) {
      q.running = null;
      return;
    }
    // lo que se pidió mientras tanto: un guardado más, con el estado de ahora
    final again = q.running = _drain(next, q);
    unawaited(again.then((_) => w?.complete(), onError: (Object e, StackTrace st) => w?.completeError(e, st)));
    await again;
  }

  Future<void> _saveNow(NotebookDoc doc) async {
    final nb = doc.nb;
    // lo sucio se toma y se copia SIN esperar nada en el medio: lo que se edite desde ahora
    // se marca de nuevo y queda para el próximo guardado
    final taken = doc.takeDirty();
    try {
      final sheets = List.of(nb.sheets);
      final disk = _disk[nb.id];
      final loaded = doc.loadedSheets;
      // sin estado en disco (primer guardado) o todo sucio: se guardan todas las CARGADAS.
      // Si no, las sucias y las que nunca se escribieron (hojas nuevas, o una rota que se apartó).
      // Las hojas sin cargar NUNCA entran: su archivo es la verdad y no hay nada en memoria para escribir.
      final ids = <String>{
        for (final m in sheets)
          if (loaded.contains(m.id) &&
              (disk == null || taken.all || taken.ids.contains(m.id) || !disk.hashes.containsKey(m.id)))
            m.id,
      };
      assert(ids.every(loaded.contains), 'se intenta guardar una hoja sin cargar');
      final contents = doc.splitSheets(ids); // copia solo esas hojas: se puede seguir editando
      final order = [
        for (final m in sheets)
          if (ids.contains(m.id) && contents.containsKey(m.id)) m,
      ];
      final encoded = await _encodeInIsolate([for (final m in order) contents[m.id]!]);
      final state = _disk.putIfAbsent(nb.id, () => _DiskState({}, '', {}));
      final now = DateTime.now().millisecondsSinceEpoch;
      var wrote = false; // se escribió algún archivo (para avisar a la sincronización)
      for (var k = 0; k < order.length; k++) {
        final m = order[k];
        final (bytes, hash, digest) = encoded[k];
        if (!doc.isLoaded(m.id)) {
          Log.e('storage', 'NO se escribe la hoja ${m.id}: no está cargada');
          continue;
        }
        if (state.hashes[m.id] == hash && await sheetFile(nb.id, m.id).exists()) {
          state.digests[m.id] = digest;
          continue;
        }
        m
          ..rev += 1
          ..updated = now;
        await _writeBytes(sheetFile(nb.id, m.id), bytes);
        onSheetWrite?.call(nb.id, m.id);
        wrote = true;
        state.hashes[m.id] = hash;
        state.digests[m.id] = digest; // ya está en disco: si algo falla más adelante, el hash es el cierto
      }
      final metaJson = jsonEncode(_diskJson(nb));
      if (metaJson != state.meta || !await _nbFile(nb.id).exists()) {
        await _writeBytes(_nbFile(nb.id), utf8.encode(metaJson));
        state.meta = metaJson;
        _metaDone[nb.id] = jsonEncode(_metaOf(nb));
        wrote = true;
      }
      // las hojas borradas, al final: si se corta antes, solo sobran archivos
      // (también las que no estaban cargadas: su archivo se conoce por notebook.json)
      // OJO: las hojas de TODAS las secciones (las de las otras secciones no están en `sheets` y no se pueden borrar)
      final alive = {for (final m in nb.allSheets) m.id};
      for (final gone in {...state.onDisk, ...state.hashes.keys}.where((id) => !alive.contains(id)).toList()) {
        final f = sheetFile(nb.id, gone);
        if (await f.exists()) await f.delete();
        wrote = true;
        state.hashes.remove(gone);
        state.digests.remove(gone);
      }
      state.onDisk = alive;
      if (wrote) onSaved?.call(nb.id);
    } catch (_) {
      doc.restoreDirty(taken); // no se guardó: sigue sucio
      rethrow;
    }
  }

  /// Borra los archivos sueltos de una hoja que ya no está en el cuaderno ni en el disco cache.
  Future<void> _sweep(Notebook nb) async {
    if (nb.sheets.isEmpty) return;
    final d = _sheetsDir(nb.id);
    if (!await d.exists()) return;
    final ids = {for (final s in nb.allSheets) '${s.id}.sheet'}; // de todas las secciones
    await for (final e in d.list()) {
      if (e is! File) continue;
      final name = e.uri.pathSegments.last;
      if (name.endsWith('.tmp') || (name.endsWith('.sheet') && !ids.contains(name))) await e.delete();
    }
  }

  /// Saca del disco todo lo de un cuaderno (después de esperar que termine de guardarse).
  Future<void> removeNotebookFiles(String id) async {
    await _queues[id]?.running?.catchError((_) {});
    while (_metaJobs.isNotEmpty) {
      await Future.wait(_metaJobs.toList()); // que no reescriba notebook.json a mitad del borrado
    }
    _disk.remove(id);
    _metaDone.remove(id);
    final d = nbDir(id);
    if (await d.exists()) await d.delete(recursive: true);
  }

  /// Borra el cuaderno (carpeta incluida) y lo saca del índice.
  Future<void> deleteNotebook(NotesIndex idx, Notebook nb) async {
    idx.notebooks.remove(nb);
    await saveIndex(idx);
    await removeNotebookFiles(nb.id);
  }

  // ================= para la sincronización (lib/sync) =================
  // La sincronización escribe y borra archivos de cuadernos CERRADOS por acá (nunca los de uno abierto en el editor:
  // ver SyncEngine). Pasan por las mismas escrituras atómicas y colas que el resto, y solo se aceptan rutas conocidas.

  /// El archivo de [rel] (ruta relativa de sync_paths.dart o `sync_state.json`).
  File syncFile(String rel) => File('${dir.path}/${_checkSyncPath(rel)}');

  static String _checkSyncPath(String rel) {
    if (rel != kSyncStateFile && rel != kSyncCryptoCacheFile && !isSyncPath(rel)) {
      throw ArgumentError('ruta no sincronizable: $rel');
    }
    return rel;
  }

  /// Escribe [rel] de forma atómica (temporal + rename), esperando que termine el guardado en curso de su cuaderno.
  Future<void> writeSyncFile(String rel, List<int> bytes) async {
    final nb = notebookIdOf(_checkSyncPath(rel));
    if (nb != null) await _idle(nb);
    if (rel == 'index.json') {
      await _writeIndexBytes(bytes); // el índice bueno de antes pasa a index.json.bak
    } else {
      await _writeBytes(syncFile(rel), bytes);
    }
    if (nb != null) {
      _disk.remove(nb); // lo que recuerda del disco ya no vale: al abrir se vuelve a leer
      _metaDone.remove(nb);
    }
  }

  Future<void> deleteSyncFile(String rel) async {
    final nb = notebookIdOf(_checkSyncPath(rel));
    if (nb != null) await _idle(nb);
    final f = syncFile(rel);
    if (await f.exists()) await f.delete();
    if (nb != null) {
      _disk.remove(nb);
      _metaDone.remove(nb);
    }
  }

  // ---- cuaderno ABIERTO en el editor (sincronización en vivo) ----
  // Ninguno de estos métodos hace `_disk.remove`: mantienen coherente lo que se recuerda del disco para que el guardado y
  // [unloadSheets] sigan andando. Ninguno llama a [onSaved]: lo que se aplica ya es lo de la nube, no hay nada que subir.

  /// El md5 del archivo [f] (null si no existe): el mismo que usa la sincronización.
  Future<String?> _fileMd5(File f) async => await f.exists() ? _hash(await f.readAsBytes()) : null;

  /// El md5 del archivo de la hoja [sheetId] en disco (null si no existe).
  Future<String?> sheetFileMd5(String nbId, String sheetId) => _fileMd5(sheetFile(nbId, sheetId));

  /// El md5 del `notebook.json` de [nbId] en disco (null si no existe). Sincrónico: se usa en el mismo turno en que se aplica
  /// algo a la memoria, sin que nada se cuele en el medio.
  String? notebookJsonMd5Sync(String nbId) {
    final f = _nbFile(nbId);
    return f.existsSync() ? _hash(f.readAsBytesSync()) : null;
  }

  /// Hay un guardado de [nbId] en curso.
  bool isSaving(String nbId) => _queues[nbId]?.running != null;

  /// En memoria hay datos del cuaderno (orden, títulos, secciones...) que todavía no están en su notebook.json. La última
  /// hoja vista de cada sección (`last`) no cuenta: cambia con cada scroll y no es un cambio que haya que guardar.
  bool hasUnsavedMeta(NotebookDoc doc) {
    final st = _disk[doc.nb.id];
    if (st == null) return true;
    String key(Object? j) {
      final m = Map<String, dynamic>.of(j as Map<String, dynamic>);
      m['sections'] = [
        for (final s in (m['sections'] as List? ?? const []))
          Map<String, dynamic>.of(s as Map<String, dynamic>)..remove('last'),
      ];
      return jsonEncode(m);
    }

    try {
      return key(_diskJson(doc.nb)) != key(jsonDecode(st.meta));
    } catch (_) {
      // no se pudo comparar: se asume que cambió
      return true;
    }
  }

  /// Reemplaza el contenido de la hoja [sheetId] de [doc] (abierto) por [bytes] (un `.sheet` válido). Solo si el archivo en
  /// disco sigue teniendo el md5 [expectDiskMd5] y la hoja se puede soltar ([canUnload] además de las reglas de
  /// [unloadSheets]: no sucia, sin guardado en curso, igual a su archivo). Si estaba cargada se suelta, se escribe y se vuelve
  /// a cargar (el editor se entera por [NotebookDoc.addLoadListener]). Si el usuario dibuja en la hoja mientras está suelta,
  /// el trazo queda "caído" y al cargarla se junta y se marca sucia: no se pierde. false = no se pudo, no se tocó nada.
  Future<bool> replaceSheetLive(
    NotebookDoc doc,
    String sheetId,
    Uint8List bytes,
    String expectDiskMd5, {
    bool Function(String id)? canUnload,
  }) async {
    final nb = doc.nb;
    if (!nb.allSheets.any((m) => m.id == sheetId)) {
      return false; // (una hoja de otra sección no está en [doc]: solo su archivo)
    }
    await _idle(nb.id);
    final f = sheetFile(nb.id, sheetId);
    if (await _fileMd5(f) != expectDiskMd5) return false;
    final wasLoaded = doc.isLoaded(sheetId);
    if (wasLoaded) {
      final r = await unloadSheets(doc, [sheetId], canUnload: canUnload);
      if (!r.unloaded.contains(sheetId)) return false;
    }
    try {
      if (await _fileMd5(f) != expectDiskMd5 || _queues[nb.id]?.running != null) return false;
      await _writeBytes(f, bytes);
      final st = _disk[nb.id];
      st?.hashes.remove(sheetId); // se vuelven a anotar al cargar
      st?.digests.remove(sheetId);
      return true;
    } finally {
      if (wasLoaded) await loadSheets(doc, [sheetId]);
    }
  }

  /// Escribe el archivo de una hoja que [nb] todavía no tiene (llega antes que el notebook.json que la nombra). false si el
  /// cuaderno ya la tiene o si el archivo ya existe.
  Future<bool> writeNewSheetLive(Notebook nb, String sheetId, Uint8List bytes) async {
    if (nb.allSheets.any((m) => m.id == sheetId)) return false;
    final f = sheetFile(nb.id, sheetId);
    if (await f.exists()) return false;
    await _writeBytes(f, bytes); // el guardado solo borra ids de `onDisk` / `hashes`: este no está en ninguno
    return true;
  }

  /// Borra el archivo de una hoja que [nb] ya no tiene. false si la sigue teniendo o si en disco no está lo que se esperaba.
  Future<bool> deleteSheetLive(Notebook nb, String sheetId, String expectDiskMd5) async {
    if (nb.allSheets.any((m) => m.id == sheetId)) return false;
    await _idle(nb.id);
    final f = sheetFile(nb.id, sheetId);
    if (await _fileMd5(f) != expectDiskMd5 || nb.allSheets.any((m) => m.id == sheetId)) return false;
    await f.delete();
    final st = _disk[nb.id];
    st?.hashes.remove(sheetId);
    st?.digests.remove(sheetId);
    st?.onDisk.remove(sheetId);
    return true;
  }

  /// Después de aplicar en memoria un notebook.json de la nube: lo escribe tal cual ([bytes]: así su md5 en disco es el de la
  /// base de la sincronización y no hay ida y vuelta) y deja anotado que lo que hay en memoria es lo guardado. Se llama en el
  /// mismo turno en que se aplicó a la memoria (sin await antes): la escritura queda encolada antes que cualquier guardado
  /// posterior, que además lleva la estructura nueva. Quien llama se asegura de que no haya un guardado en curso ([isSaving]).
  Future<void> adoptNotebookJsonLive(NotebookDoc doc, Uint8List bytes) {
    final nb = doc.nb;
    final write = _writeBytes(_nbFile(nb.id), bytes);
    final st = _disk[nb.id];
    if (st != null) {
      st.meta = jsonEncode(_diskJson(nb));
      st.onDisk = {for (final m in nb.allSheets) m.id};
    }
    _metaDone[nb.id] = jsonEncode(_metaOf(nb));
    return write;
  }

  /// Saca las carpetas vacías de un cuaderno al que la sincronización le borró todos los archivos.
  Future<void> pruneEmptyNotebookDir(String id) async {
    final sheets = _sheetsDir(id);
    if (await sheets.exists() && await sheets.list().isEmpty) await sheets.delete();
    final d = nbDir(id);
    if (await d.exists() && await d.list().isEmpty) await d.delete();
  }

  // ================= preferencias =================
  Future<Map?> loadPrefs() async {
    try {
      return jsonDecode(await _prefs.readAsString()) as Map;
    } catch (_) {
      // sin ajustes (o rotos): quedan los de fábrica
      return null;
    }
  }

  /// Mezcla [p] con lo que ya hay: así las herramientas y las opciones de actualización
  /// (que se guardan por separado) no se pisan entre sí.
  /// Lo que se guardó en esta sesión (lo último gana). Cada guardado escribe todo esto encima de lo que hay en disco:
  /// dos guardados seguidos sin esperar no se pisan aunque se crucen.
  final Map<String, dynamic> _prefsSet = {};

  Future<void> savePrefs(Map<String, dynamic> p) {
    // un valor que no se puede escribir (NaN, un objeto raro) se rechaza ANTES de entrar a [_prefsSet]: si no, como cada
    // guardado escribe todo lo de la sesión, haría fallar todos los guardados siguientes
    try {
      jsonEncode(p);
    } catch (e, st) {
      return Future.error(e, st);
    }
    _prefsSet.addAll(p);
    return _track(_savePrefs(p));
  }

  /// Las preferencias con lo último que se eligió, aunque todavía no haya terminado de escribirse.
  Future<Map?> loadPrefsSettled() async => {...?(await loadPrefs()), ..._prefsSet};

  Future<void> _savePrefs(Map<String, dynamic> p) async {
    final prev = await loadPrefs();
    await _writeJson(_prefs, {...?prev?.cast<String, dynamic>(), ..._prefsSet});
  }
}

Future<R> _compute<R>(R Function() f) => Storage.useIsolates ? Isolate.run(f) : Future.sync(f);

// Los isolates se lanzan desde funciones sueltas: así el mensaje no arrastra a la [Storage].
Future<List<SheetContent?>> _decodeInIsolate(List<Uint8List?> raw) => _compute(
  () => [
    for (final b in raw)
      if (b == null) null else _tryDecode(b),
  ],
);

/// Decodifica y saca la huella del contenido de cada hoja.
///
/// Con varias hojas se reparten entre hasta [Storage.loadParallelism] isolates que corren a la vez (decodificar, armar
/// las mallas y sacar la huella de una hoja de ~46k puntos son ~100 ms; en serie, abrir con 5 hojas eran ~0,5 s).
/// El resultado vuelve en el orden pedido.
Future<List<(SheetContent, String)?>> _decodeDigestInIsolate(List<Uint8List?> raw, List<bool> meshOf) async {
  final par = Storage.useIsolates ? min(Storage.loadParallelism, raw.length) : 1;
  final feather = meshFeather; // el global no viaja al isolate: se manda el vigente
  // (los estáticos no viajan al isolate: [meshOf] dice, por hoja, si se arman las mallas ahí)
  if (par <= 1) {
    return _compute(
      () => [
        for (var i = 0; i < raw.length; i++)
          if (raw[i] == null) null else _tryDecodeDigest(raw[i]!, meshOf[i], feather),
      ],
    );
  }
  // reparto alternado: una hoja por isolate si hay tantos como hojas
  final groups = <List<int>>[
    for (var g = 0; g < par; g++) [for (var i = g; i < raw.length; i += par) i],
  ];
  final parts = await Future.wait([
    for (final g in groups)
      _compute(() => [for (final i in g) raw[i] == null ? null : _tryDecodeDigest(raw[i]!, meshOf[i], feather)]),
  ]);
  final out = List<(SheetContent, String)?>.filled(raw.length, null);
  for (var g = 0; g < groups.length; g++) {
    for (var j = 0; j < groups[g].length; j++) {
      out[groups[g][j]] = parts[g][j];
    }
  }
  return out;
}

(SheetContent, String)? _tryDecodeDigest(Uint8List b, bool mesh, double feather) {
  final c = _tryDecode(b);
  if (c == null) return null;
  // las mallas de los trazos se arman acá, fuera del hilo de la UI (los buffers viajan sin copiarse)
  if (mesh) {
    for (final s in c.strokes) {
      s.mesh = buildStrokeMesh(s, feather: feather);
    }
  }
  return (c, sheetDigest(c));
}

// Desde una función suelta para que el isolate no arrastre la `Storage` (ni su estado) en el mensaje.
Future<List<StrokeMesh?>> _meshSpecs(
  List<(String, String, String, double, double, List<double>, PaintParams?)> specs,
  double feather,
) => _compute(
  () => [for (final s in specs) buildStrokeMesh(Stroke(s.$1, s.$2, s.$3, s.$4, s.$6, s.$5, s.$7), feather: feather)],
);

Future<List<String>> _digestInIsolate(List<SheetContent> contents) =>
    _compute(() => [for (final c in contents) sheetDigest(c)]);

/// (bytes, hash de los bytes, huella del contenido)
Future<List<(Uint8List, String, String)>> _encodeInIsolate(List<SheetContent> contents) =>
    _compute(() => [for (final c in contents) _encodeHashed(c)]);

(Uint8List, String, String) _encodeHashed(SheetContent c) {
  final b = encodeSheet(c);
  return (b, _hash(b), sheetDigest(c));
}

SheetContent? _tryDecode(Uint8List b) {
  try {
    return decodeSheet(b);
  } on SheetFormatException {
    return null;
  }
}

String _hash(Uint8List b) => md5.convert(b).toString();

class _DiskState {
  final Map<String, String> hashes; // id de hoja → hash de su archivo (solo las hojas cuyo archivo se leyó o escribió)
  final digests = <String, String>{}; // id de hoja → huella de su contenido en disco (ver [sheetDigest])
  String meta; // notebook.json como está escrito
  Set<String> onDisk; // ids de las hojas que figuran en el notebook.json de disco (aunque no estén cargadas)
  _DiskState(this.hashes, this.meta, this.onDisk);
}

/// Un texto o nota de una hoja leída de disco (ver [Storage.readSheetTexts]).
typedef SheetText = ({String id, double y, String text, bool sticky});

List<SheetText> _textsOf(Uint8List b) {
  final c = _tryDecode(b);
  if (c == null) return [];
  return [
    for (final t in c.texts) (id: t.id, y: t.y, text: t.text, sticky: false),
    for (final it in c.items)
      if (it.type == 'sticky') (id: it.id, y: it.y, text: it.text, sticky: true),
  ];
}

class _SaveQueue {
  Future<void>? running;
  NotebookDoc? waiting; // pedido mientras se guardaba
  Completer<void>? waiters;
}
