import 'dart:convert';
import 'dart:io';
import 'dart:isolate';
import 'dart:typed_data';

import 'package:archive/archive.dart';

import '../core/domain/domain.dart';
import '../core/domain/ports.dart';
import '../core/font_name.dart';
import '../core/log.dart';
import '../data/font_library.dart';
import '../data/sheet_codec.dart';
import '../data/storage.dart';
import '../data/sync_paths.dart';

/// Versión del formato de los archivos `.vynote` que escribe esta app. Se rechazan los de una versión más nueva.
const kVynoteFormat = 1;

enum VynoteError {
  notReadable,
  missingFile,
  brokenFile,
  notVynote,
  newerVersion,
  brokenSheetList,
  noSheets,
  brokenSheet,
  brokenSheetAny,
  invalidNames,
  notZip,
  noNotebooks,
  other,
}

/// El archivo no se pudo importar (roto, de otra app o de una versión más nueva). [message] se le muestra al usuario.
class VynoteException implements Exception {
  final String message;

  /// Qué pasó, para que la pantalla lo muestre en el idioma de la app ([message] queda en español para los logs).
  final VynoteError kind;

  /// Nombre del archivo o de la hoja a la que se refiere el error, si aplica.
  final String? arg;
  VynoteException(this.message, {this.kind = VynoteError.other, this.arg});
  @override
  String toString() => message;
}

/// Un `.vynote` es un ZIP con:
///   `manifest.json`            {app, format, name, bg, paper, spacing, size, sheets, exported}
///   `notebook.json`            secciones, orden y datos de las hojas (igual que en disco; todas las secciones)
///   `sheets/<hoja>.sheet`      el archivo de cada hoja tal cual está en disco (sin decodificar)
///   `media/<archivo>`          las imágenes y audios que usan las hojas
///   `fonts/<archivo>`          las fuentes importadas que usan los textos de las hojas (`u-<16 hex>.ttf` u `.otf`)
/// Las hojas no cargadas se copian de disco: no hace falta cargarlas. Lo que esté sin guardar tiene que guardarse antes
/// (la pantalla del cuaderno hace flush).
Future<Uint8List> exportNotebookBytes(NotebookStore store, Notebook nb) async {
  await store.settle(nb.id);
  final zip = Archive();
  final media = <String>{}, fonts = <String>{};
  for (final m in nb.allSheets) {
    final f = store.sheetFile(nb.id, m.id);
    if (!await f.exists()) continue; // hoja nueva que nunca se escribió: queda vacía al importar
    final bytes = await f.readAsBytes();
    zip.add(ArchiveFile.bytes('sheets/${m.id}.sheet', bytes));
    final used = await _compute(store.isolates, () => _usedByOf(bytes));
    media.addAll(used.media);
    fonts.addAll(used.fonts);
  }
  for (final m in nb.allSheets) {
    if (m.image != null) media.add(m.image!);
  }
  if (nb.image != null) media.add(nb.image!);
  for (final name in media) {
    final f = store.media(name);
    if (await f.exists()) zip.add(ArchiveFile.bytes('media/$name', await f.readAsBytes()));
  }
  for (final id in fonts) {
    for (final ext in const ['ttf', 'otf']) {
      final f = File('${store.dir.path}/fonts/$id.$ext');
      if (await f.exists()) {
        zip.add(ArchiveFile.bytes('fonts/$id.$ext', await f.readAsBytes()));
        break;
      }
    }
  }
  final manifest = {
    'app': 'Vynote',
    'format': kVynoteFormat,
    'notebookFormat': Notebook.kFormat,
    'name': nb.name,
    'bg': nb.bg,
    if (nb.image != null) 'image': nb.image,
    'paper': nb.paper,
    'spacing': nb.spacing,
    if (nb.size != 'a4') 'size': nb.size,
    if (nb.canvas) 'canvas': true,
    if (nb.canvas) 'canvasW': nb.canvasW,
    'sheets': nb.totalSheets,
    'exported': DateTime.now().millisecondsSinceEpoch,
  };
  zip.add(ArchiveFile.bytes('manifest.json', utf8.encode(jsonEncode(manifest))));
  zip.add(ArchiveFile.bytes('notebook.json', utf8.encode(jsonEncode(nb.sheetsJson()))));
  return Uint8List.fromList(ZipEncoder().encode(zip));
}

/// Nombres de archivo de media que usan las imágenes y audios de esta hoja, y ids de las fuentes importadas que usan
/// los tramos de sus textos.
({Set<String> media, Set<String> fonts}) _usedByOf(Uint8List sheet) {
  try {
    final c = decodeSheet(sheet);
    return (
      media: {
        for (final it in c.items)
          if (it.file != null) it.file!,
      },
      fonts: {
        for (final t in c.texts)
          for (final p in t.body.paras)
            for (final r in p.runs)
              if (r.style.font != null && isUserFontId(r.style.font!)) r.style.font!,
      },
    );
  } on SheetFormatException {
    return (media: <String>{}, fonts: <String>{});
  }
}

/// Importa el `.vynote` [bytes] como un cuaderno NUEVO (id nuevo; no pisa nada) y lo devuelve ya escrito en disco,
/// pero sin agregarlo al índice (eso lo hace quien llama). [taken]: nombres de cuadernos que ya existen: si el del
/// archivo choca se llama "X (importado)". Valida todo antes de escribir; si el archivo está roto lanza [VynoteException]
/// y no deja nada en disco.
Future<Notebook> importNotebookBytes(
  Storage store,
  Uint8List bytes, {
  required Set<String> taken,
  String? folder,
}) async {
  final Archive zip;
  try {
    zip = ZipDecoder().decodeBytes(bytes);
  } catch (_) {
    // se informa como VynoteException
    throw VynoteException('El archivo no es un cuaderno de Vynote (no se puede leer).', kind: VynoteError.notReadable);
  }
  final files = <String, ArchiveFile>{
    for (final f in zip)
      if (f.isFile) f.name: f,
  };

  Map readJson(String name) {
    final f = files[name];
    if (f == null) {
      throw VynoteException(
        'Al archivo le falta $name: está roto o no es de Vynote.',
        kind: VynoteError.missingFile,
        arg: name,
      );
    }
    try {
      return jsonDecode(utf8.decode(f.readBytes()!)) as Map;
    } catch (_) {
      // se informa como VynoteException
      throw VynoteException('$name está roto.', kind: VynoteError.brokenFile, arg: name);
    }
  }

  final manifest = readJson('manifest.json');
  // los `.opennote` de antes del cambio de nombre traen app 'OpenNote': se siguen aceptando
  if (!{'Vynote', 'OpenNote'}.contains(manifest['app']) || manifest['format'] is! int) {
    throw VynoteException('El archivo no es un cuaderno de Vynote.', kind: VynoteError.notVynote);
  }
  if ((manifest['format'] as int) > kVynoteFormat) {
    throw VynoteException(
      'El archivo es de una versión más nueva de Vynote. Actualizá la app para abrirlo.',
      kind: VynoteError.newerVersion,
    );
  }
  final List<SheetMeta> sheets;
  final Map nbJson;
  try {
    nbJson = readJson('notebook.json');
    // se lee con el mismo código que el disco: archivos viejos (sin secciones) quedan en "General"
    sheets = (Notebook('', '')..loadSheetsJson(nbJson)).allSheets;
  } on VynoteException {
    rethrow;
  } catch (_) {
    // se informa como VynoteException
    throw VynoteException('La lista de hojas está rota.', kind: VynoteError.brokenSheetList);
  }
  if (sheets.isEmpty) throw VynoteException('El cuaderno no tiene hojas.', kind: VynoteError.noSheets);
  final ids = <String>{};
  for (final m in sheets) {
    // los ids son nombres de archivo: nada de rutas ni repetidos
    if (!isSafeId(m.id) || !ids.add(m.id)) {
      throw VynoteException('La lista de hojas está rota.', kind: VynoteError.brokenSheetList);
    }
  }

  final sheetFiles = <String, Uint8List>{};
  for (final m in sheets) {
    final f = files['sheets/${m.id}.sheet'];
    if (f == null) continue; // hoja sin archivo: vacía
    List<int>? data;
    try {
      data = f.readBytes(); // una entrada dañada del zip (CRC, cifrada) tira acá
    } catch (_) {
      // una entrada dañada se informa como VynoteException
      data = null;
    }
    if (data == null) throw VynoteException('La hoja ${m.id} está rota.', kind: VynoteError.brokenSheet, arg: m.id);
    final b = Uint8List.fromList(data);
    final ok = await _compute(store.isolates, () {
      try {
        decodeSheet(b);
        return true;
      } on SheetFormatException {
        return false;
      }
    });
    if (!ok) throw VynoteException('Una hoja del archivo está rota.', kind: VynoteError.brokenSheetAny);
    sheetFiles[m.id] = b;
  }
  final media = <String, Uint8List>{};
  for (final f in files.values) {
    if (!f.name.startsWith('media/')) continue;
    final name = f.name.substring(6);
    if (!isSafeFileName(name)) {
      throw VynoteException('El archivo tiene nombres no válidos.', kind: VynoteError.invalidNames);
    }
    List<int>? d;
    try {
      d = f.readBytes();
    } catch (_) {
      // se informa como VynoteException
      throw VynoteException('El archivo está roto.', kind: VynoteError.brokenFile, arg: f.name);
    }
    if (d != null) media[name] = Uint8List.fromList(d);
  }

  // las fuentes importadas: solo las de nombre válido y con cabecera de fuente; lo que ya está no se pisa
  final fonts = <String, Uint8List>{};
  for (final f in files.values) {
    if (!f.name.startsWith('fonts/') || syncKind(f.name) != SyncKind.font) continue;
    try {
      final d = f.readBytes();
      if (d == null) continue;
      final b = Uint8List.fromList(d);
      if (fontKindOf(b) != null && b.length <= FontLibrary.kMaxBytes) fonts[f.name.substring(6)] = b;
    } catch (_) {
      // una fuente dañada se ignora: el cuaderno entra igual
    }
  }

  final name = _uniqueName(
    manifest['name'] is String && (manifest['name'] as String).trim().isNotEmpty
        ? (manifest['name'] as String).trim()
        : 'Cuaderno',
    taken,
  );
  final nb =
      Notebook(
          newId('n'),
          name,
          bg: manifest['bg'] is String ? manifest['bg'] as String : 'lined',
          image: manifest['image'] is String ? manifest['image'] as String : null,
          paper: manifest['paper'] is String ? manifest['paper'] as String : '#fffefb',
          spacing: manifest['spacing'] is num ? (manifest['spacing'] as num).toDouble() : null,
          size: validPaperSize(manifest['size']),
          canvas: manifest['canvas'] == true,
          canvasW: (manifest['canvasW'] is num ? (manifest['canvasW'] as num).toDouble() : kCanvasW0)
              .clamp(kCanvasW0, 1e6)
              .toDouble(),
          folder: folder,
        )
        ..loadSheetsJson(nbJson) // secciones y hojas (las secciones se conservan al importar)
        ..touch();
  // la media es compartida: lo que ya está no se pisa
  for (final e in media.entries) {
    final f = store.media(e.key);
    if (!await f.exists()) await f.writeAsBytes(e.value, flush: true);
  }
  await store.writeImportedNotebook(nb, sheetFiles);
  if (fonts.isNotEmpty) {
    try {
      final dir = Directory('${store.dir.path}/fonts');
      await dir.create(recursive: true);
      for (final e in fonts.entries) {
        final f = File('${dir.path}/${e.key}');
        if (await f.exists()) continue;
        final tmp = File('${f.path}.tmp');
        await tmp.writeAsBytes(e.value, flush: true);
        await tmp.rename(f.path);
      }
      await FontLibrary.instance.refresh();
    } catch (err, st) {
      // el cuaderno ya entró: sin sus fuentes se ve con la automática
      Log.w('vynote', 'no se pudieron guardar las fuentes del archivo', err, st);
    }
  }
  return nb;
}

String _uniqueName(String base, Set<String> taken) {
  if (!taken.contains(base)) return base;
  var n = 1, name = '$base (importado)';
  while (taken.contains(name)) {
    name = '$base (importado ${++n})';
  }
  return name;
}

Future<R> _compute<R>(bool isolates, R Function() f) => isolates ? Isolate.run(f) : Future.sync(f);
