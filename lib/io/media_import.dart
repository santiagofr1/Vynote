import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show Size;

import 'package:audioplayers/audioplayers.dart';
import 'package:file_picker/file_picker.dart';
import 'package:image_picker/image_picker.dart';

import '../core/domain/domain.dart';
import '../core/domain/ports.dart';
import '../rendering/pdf_pages.dart';
import 'export.dart';

/// Selectores del sistema. Son variables para que los tests los reemplacen
/// (los tests no pueden tocar la galería ni la cámara de verdad).
class Pickers {
  static Future<File?> Function(bool camera) image = (camera) async {
    final x = await ImagePicker().pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 2400,
      imageQuality: 88,
    );
    return x == null ? null : File(x.path);
  };

  static Future<(Uint8List, String)?> Function() pdf = () async {
    final r = await FilePicker.pickFiles(type: FileType.custom, allowedExtensions: ['pdf']);
    final f = r.isEmpty ? null : r.first;
    if (f?.path == null) return null;
    return (await File(f!.path!).readAsBytes(), f.name.replaceAll(RegExp(r'\.pdf$', caseSensitive: false), ''));
  };

  /// Un archivo para importar como cuaderno (bytes y nombre); null si se canceló. En Android el selector no conoce
  /// `.vynote`: ahí sin filtro (el contenido se valida igual al importar).
  static Future<(Uint8List, String)?> Function() importFile = () async {
    final mobile = Platform.isAndroid || Platform.isIOS;
    final r = await FilePicker.pickFiles(
      type: mobile ? FileType.any : FileType.custom,
      allowedExtensions: mobile ? null : ['vynote', 'opennote', 'pdf', 'png', 'jpg', 'jpeg'],
    );
    final f = r.isEmpty ? null : r.first;
    if (f?.path == null) return null;
    return (await File(f!.path!).readAsBytes(), f.name);
  };

  /// El `.zip` de una carpeta exportada en formato Vynote, en bytes para importar; null si se canceló. Sin filtro de extensión.
  static Future<Uint8List?> Function() folderZip = () async {
    final r = await FilePicker.pickFiles(type: FileType.any);
    final p = r.isEmpty ? null : r.first.path;
    return p == null ? null : File(p).readAsBytes();
  };

  /// Una imagen (PNG / JPG) de la tablet para usar de fondo de hoja; null si se canceló.
  static Future<File?> Function() bgImage = () async {
    final r = await FilePicker.pickFiles(type: FileType.image);
    final p = r.isEmpty ? null : r.first.path;
    return p == null ? null : File(p);
  };

  /// Cuánto dura un audio (ms); variable para que los tests no necesiten el plugin de audio.
  static Future<int> Function(File) audioLength = audioDuration;

  static Future<File?> Function() audio = () async {
    final r = await FilePicker.pickFiles(type: FileType.audio);
    final p = r.isEmpty ? null : r.first.path;
    return p == null ? null : File(p);
  };
}

/// Imagen (galería o cámara) → elemento listo para insertar, con la proporción de la foto.
Future<Item?> makeImageItem(NotebookStore store, {required bool camera}) async {
  final f = await Pickers.image(camera);
  if (f == null) return null;
  final bytes = await f.readAsBytes();
  final img = await decodeImage(bytes);
  final ext = mediaExt(f.path, 'jpg') == 'png' ? 'png' : 'jpg';
  final name = await store.addMedia(bytes, ext);
  const w = 560.0;
  final h = w * img.height / img.width;
  img.dispose();
  return Item(newId('i'), 'image', 0, 0, w, h, file: name);
}

Item makeSticky() => Item(newId('i'), 'sticky', 0, 0, 320, 240, color: '#fde68a');

/// Audio ya guardado en media/ ([file]) de [dur] ms, con el nombre [name] (en `Item.text`; vacío = sin nombre).
Item makeAudioItem(String file, int dur, {String name = ''}) =>
    Item(newId('i'), 'audio', 0, 0, 360, 64, file: file, dur: dur, text: name);

/// Nombre por defecto de un audio nuevo: "Audio N", con N = el mayor número de "Audio N" que ya hay en [items] + 1.
/// Ve solo los elementos de las hojas cargadas (las otras no están en memoria).
String nextAudioName(Iterable<Item> items, {String prefix = 'Audio'}) {
  var top = 0;
  for (final it in items) {
    if (it.type != 'audio') continue;
    final n = int.tryParse(RegExp('^${RegExp.escape(prefix)} (\\d+)\$').firstMatch(it.text.trim())?.group(1) ?? '');
    if (n != null && n > top) top = n;
  }
  return '$prefix ${top + 1}';
}

/// Duración en ms (0 si no se puede leer).
Future<int> audioDuration(File f) async {
  final p = AudioPlayer();
  try {
    await p.setSource(DeviceFileSource(f.path));
    final d = await p.getDuration().timeout(const Duration(seconds: 4), onTimeout: () => null);
    return d?.inMilliseconds ?? 0;
  } catch (_) {
    // sin duración legible: se guarda 0
    return 0;
  } finally {
    await p.dispose();
  }
}

/// La extensión para el nombre en media/ de un archivo elegido ([path]): solo la del NOMBRE del archivo (no la de las
/// carpetas) y solo si son letras y números (hasta 8). Si no, [fallback]. Todo nombre de media/ tiene que encajar en
/// sync_paths.dart: una extensión con espacios, barras o muy larga dejaba el archivo sin sincronizar (o sin copiar).
String mediaExt(String path, String fallback) {
  final name = path.split(RegExp(r'[/\\]')).last;
  final dot = name.lastIndexOf('.');
  final ext = dot < 0 ? '' : name.substring(dot + 1).toLowerCase();
  return RegExp(r'^[a-z0-9]{1,8}$').hasMatch(ext) ? ext : fallback;
}

Future<Item?> makeAudioFileItem(NotebookStore store, {String name = ''}) async {
  final f = await Pickers.audio();
  if (f == null) return null;
  final ext = mediaExt(f.path, 'm4a');
  final file = await store.addMediaFile(f, ext);
  return makeAudioItem(file, await Pickers.audioLength(store.media(file)), name: name);
}

/// PDF → una hoja nueva por cada página del PDF. El PDF se guarda UNA vez en media/ y cada hoja trae un elemento
/// `pdf` con su página (se dibuja a demanda, ver pdf_pages.dart): no se rasteriza nada al importar. Cada hoja viene
/// con su contenido (coordenadas locales) y se titula "archivo · n"; quien llama la pone en el cuaderno.
Future<List<(SheetMeta, SheetContent)>> importPdf(NotebookStore store, {void Function(int)? onPage}) async {
  final picked = await Pickers.pdf();
  if (picked == null) return [];
  final (bytes, name) = picked;
  return pdfSheets(store, bytes, name, onPage: onPage);
}

/// Las hojas de un PDF ya leído ([bytes], de nombre [name]): ver [importPdf]. [titled] false las deja sin título.
/// Lista vacía si el PDF está roto o no tiene páginas (no queda nada guardado).
Future<List<(SheetMeta, SheetContent)>> pdfSheets(
  NotebookStore store,
  Uint8List bytes,
  String name, {
  bool titled = true,
  void Function(int)? onPage,
}) async {
  final file = await store.addMedia(bytes, 'pdf');
  final sizes = await pdfPages.pageSizes(store.media(file));
  if (sizes.isEmpty) {
    try {
      await store.media(file).delete(); // roto o sin páginas: no queda el archivo huérfano
    } catch (_) {
      // de mejor esfuerzo: el archivo huérfano no molesta
    }
    return [];
  }
  final out = <(SheetMeta, SheetContent)>[];
  for (var i = 0; i < sizes.length; i++) {
    var s = sizes[i];
    if (!(s.width > 0 && s.height > 0) || !s.width.isFinite || !s.height.isFinite) {
      s = const Size(595, 842); // página sin tamaño: A4
    }
    // que entre en la hoja respetando la proporción
    var w = kW, h = kW * s.height / s.width;
    if (h > kSheetH) {
      h = kSheetH;
      w = kSheetH * s.width / s.height;
    }
    final it = Item(newId('i'), 'pdf', (kW - w) / 2, (kSheetH - h) / 2, w, h, file: file, page: i);
    out.add((SheetMeta(newId('h'), title: titled ? '$name · ${i + 1}' : '', bg: 'blank'), SheetContent(items: [it])));
    onPage?.call(i + 1);
  }
  return out;
}
