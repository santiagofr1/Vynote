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

import '../core/domain/domain.dart';
import '../core/domain/ports.dart';
import '../core/log.dart';
import '../core/trace.dart';
import 'sheet_codec.dart';
import 'sync_merge.dart';
import 'sync_paths.dart';

part 'storage/index.dart';
part 'storage/isolates.dart';
part 'storage/load.dart';
part 'storage/save.dart';
part 'storage/save_state.dart';
part 'storage/sync_files.dart';
part 'storage/trash.dart';

/// Guarda todo en archivos (formato 3):
///   `<dir>/index.json`                              cuadernos (sin sus hojas)
///   `<dir>/prefs.json`                              herramientas elegidas
///   `<dir>/notebooks/<id>/notebook.json`            orden y datos de las hojas
///   `<dir>/notebooks/<id>/sheets/<hoja>.sheet`      contenido de cada hoja (binario, ver [encodeSheet])
///   `<dir>/trash/<id>/`                             cuaderno en la papelera: `notebook/` con sus archivos y `trash.json`
///                                                   (no se sincroniza)
///   `<dir>/media/`                                  imágenes y audios (compartidos)
/// Al guardar solo se escriben las hojas que cambiaron.
///
/// Cómo trabaja una [Storage]: los tests de widgets y el benchmark de apertura cambian estos valores.
class StorageOptions {
  const StorageOptions({this.isolates = true, this.loadParallelism = 4, this.meshesOnLoad = true});

  /// Codificar y decodificar hojas en otro isolate. Solo los tests de widgets lo apagan
  /// (Isolate.run no anda dentro del reloj falso de testWidgets).
  final bool isolates;

  /// Cuántos isolates decodifican hojas a la vez en [Storage.loadSheets] (1 = uno solo, como antes).
  final int loadParallelism;

  /// Si se arman las mallas de los trazos al decodificar (si no, se arman al primer dibujo).
  final bool meshesOnLoad;
}

/// Carga perezosa: [openNotebook] lee solo las hojas cercanas a la que se ve; [loadSheets] / [unloadSheets] cargan y
/// sueltan hojas mientras se scrollea. REGLA DE ORO: una hoja sin cargar NUNCA se escribe (su archivo en disco es la
/// verdad), y una hoja solo se suelta si lo que hay en memoria es lo mismo que hay en disco (misma huella de contenido).
class Storage implements NotebookStore {
  /// [root]: carpeta propia (los tests usan una temporal para no tocar tus cuadernos)
  Storage({this.root, this.options = const StorageOptions()});
  final Directory? root;
  final StorageOptions options;
  @override
  late final Directory dir;

  @override
  bool get isolates => options.isolates;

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
  @override
  File media(String name) => File('${dir.path}/media/${isSafeFileName(name) ? name : '.nombre-invalido'}');

  // Lo que pide [NotebookStore] y vive en las extensiones de `storage/*.dart`: una extensión no puede implementar una
  // interfaz, así que estos métodos solo reenvían a ella.

  @override
  Future<List<String>> loadSheets(NotebookDoc doc, Iterable<String> ids, {Set<String>? meshFirst}) =>
      StorageLoad(this).loadSheets(doc, ids, meshFirst: meshFirst);

  @override
  Future<({List<String> unloaded, List<String> healed})> unloadSheets(
    NotebookDoc doc,
    Iterable<String> ids, {
    bool Function(String id)? canUnload,
  }) => StorageLoad(this).unloadSheets(doc, ids, canUnload: canUnload);

  @override
  Future<SheetContent> readSheetContent(Notebook nb, SheetMeta m) => StorageLoad(this).readSheetContent(nb, m);

  @override
  Future<NotebookDoc> openNotebook(Notebook nb, {int around = 0, int radius = 2, bool meshAll = false}) =>
      StorageLoad(this).openNotebook(nb, around: around, radius: radius, meshAll: meshAll);

  @override
  Future<NotebookDoc> openSection(Notebook nb, String id) => StorageLoad(this).openSection(nb, id);

  @override
  Future<NotebookDoc?> loadSheetDoc(Notebook nb, int index) => StorageLoad(this).loadSheetDoc(nb, index);

  @override
  Future<List<SheetText>> readSheetTexts(Notebook nb, SheetMeta m) => StorageLoad(this).readSheetTexts(nb, m);

  @override
  Future<void> saveNotebook(NotebookDoc doc) => StorageSave(this).saveNotebook(doc);

  @override
  Future<void> settle(String nbId) => StorageSave(this).settle(nbId);

  @override
  Future<void> deleteNotebook(NotesIndex idx, Notebook nb) => StorageSave(this).deleteNotebook(idx, nb);

  @override
  Future<void> trashNotebook(NotesIndex idx, Notebook nb) => StorageTrash(this).trashNotebook(idx, nb);

  /// Manda los archivos de [nb] a la papelera sin tocar el índice (el que ya lo guardó es quien llama).
  Future<void> moveNotebookToTrash(Notebook nb) => StorageTrash(this).moveNotebookToTrash(nb);

  Future<List<TrashEntry>> listTrash() => StorageTrash(this).listTrash();

  /// Saca [id] de la papelera y lo vuelve a poner en el índice; null si ya había uno con ese id.
  Future<Notebook?> restoreFromTrash(NotesIndex idx, String id) => StorageTrash(this).restoreFromTrash(idx, id);

  Future<void> deleteFromTrash(String id) => StorageTrash(this).deleteFromTrash(id);

  Future<void> emptyTrash() => StorageTrash(this).emptyTrash();

  /// Borra lo que lleva más de [kTrashDays] días en la papelera; devuelve cuántas entradas borró.
  Future<int> purgeTrash({DateTime? now}) => StorageTrash(this).purgeTrash(now: now);

  @override
  Future<void> saveIndex(NotesIndex idx) => StorageIndex(this).saveIndex(idx);

  @override
  Future<void> writeSyncFile(String rel, List<int> bytes) => StorageSyncFiles(this).writeSyncFile(rel, bytes);

  @override
  Future<void> deleteSyncFile(String rel) => StorageSyncFiles(this).deleteSyncFile(rel);

  @override
  String? notebookJsonMd5Sync(String nbId) => StorageSyncFiles(this).notebookJsonMd5Sync(nbId);

  @override
  bool isSaving(String nbId) => StorageSyncFiles(this).isSaving(nbId);

  @override
  bool hasUnsavedMeta(NotebookDoc doc) => StorageSyncFiles(this).hasUnsavedMeta(doc);

  @override
  Future<bool> writeNewSheetLive(Notebook nb, String sheetId, Uint8List bytes) =>
      StorageSyncFiles(this).writeNewSheetLive(nb, sheetId, bytes);

  @override
  Future<bool> replaceSheetLive(
    NotebookDoc doc,
    String sheetId,
    Uint8List bytes,
    String expectDiskMd5, {
    bool Function(String id)? canUnload,
  }) => StorageSyncFiles(this).replaceSheetLive(doc, sheetId, bytes, expectDiskMd5, canUnload: canUnload);

  @override
  Future<bool> deleteSheetLive(Notebook nb, String sheetId, String expectDiskMd5) =>
      StorageSyncFiles(this).deleteSheetLive(nb, sheetId, expectDiskMd5);

  @override
  Future<void> adoptNotebookJsonLive(NotebookDoc doc, Uint8List bytes) =>
      StorageSyncFiles(this).adoptNotebookJsonLive(doc, bytes);

  @override
  Future<String> addMedia(List<int> bytes, String ext) async {
    final name = '${newId('m')}.$ext';
    await _writeBytes(media(name), bytes); // temporal + rename: la sync nunca ve el archivo a medias
    return name;
  }

  @override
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
  @override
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

  /// El último índice conocido (para sacar el camino de carpetas de cada cuaderno al escribir su notebook.json).
  NotesIndex? _idx;

  /// Lo último que se sabe que hay en el `meta` del notebook.json de cada cuaderno (para no releerlo en cada guardado).
  final _metaDone = <String, String>{};

  final _metaJobs = <Future<void>>{}; // actualizaciones de notebook.json en curso (borrar un cuaderno las espera)

  final _meshJobs = <Future<void>>[];

  // ================= preferencias =================
  Future<Map?> loadPrefs() async {
    try {
      return jsonDecode(await _prefs.readAsString()) as Map;
    } catch (e) {
      if (_prefs.existsSync()) Log.w('storage', 'prefs.json ilegible, quedan los ajustes de fábrica', e);
      // sin ajustes (o rotos): quedan los de fábrica
      return null;
    }
  }

  /// Mezcla [p] con lo que ya hay: así las herramientas y las opciones de actualización
  /// (que se guardan por separado) no se pisan entre sí.
  /// Lo que se guardó en esta sesión (lo último gana). Cada guardado escribe todo esto encima de lo que hay en disco:
  /// dos guardados seguidos sin esperar no se pisan aunque se crucen.
  final Map<String, dynamic> _prefsSet = {};

  @override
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
  @override
  Future<Map?> loadPrefsSettled() async => {...?(await loadPrefs()), ..._prefsSet};

  Future<void> _savePrefs(Map<String, dynamic> p) async {
    final prev = await loadPrefs();
    await _writeJson(_prefs, {...?prev?.cast<String, dynamic>(), ..._prefsSet});
  }
}
