import 'dart:typed_data';

import '../core/domain/domain.dart';
import '../data/storage.dart';
import 'export.dart' show decodeImage;
import 'media_import.dart';
import 'vynote_file.dart';

/// Qué archivos sabe importar la biblioteca como cuaderno nuevo.
enum ImportKind { vynote, pdf, png, jpg }

/// Qué es [bytes] mirando el CONTENIDO (no la extensión): PDF = `%PDF-` en los primeros 1024 bytes (los lectores
/// aceptan basura antes), PNG = su firma de 8 bytes, JPG = FF D8 FF, vynote = zip (50 4B 03 04). null = no soportado.
ImportKind? sniffImport(Uint8List bytes) {
  bool starts(List<int> sig) {
    if (bytes.length < sig.length) return false;
    for (var i = 0; i < sig.length; i++) {
      if (bytes[i] != sig[i]) return false;
    }
    return true;
  }

  if (starts(const [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A])) return ImportKind.png;
  if (starts(const [0xFF, 0xD8, 0xFF])) return ImportKind.jpg;
  if (starts(const [0x50, 0x4B, 0x03, 0x04])) return ImportKind.vynote;
  const pdfSig = [0x25, 0x50, 0x44, 0x46, 0x2D]; // %PDF-
  final end = bytes.length < 1024 ? bytes.length : 1024;
  for (var i = 0; i + pdfSig.length <= end; i++) {
    var ok = true;
    for (var k = 0; k < pdfSig.length; k++) {
      if (bytes[i + k] != pdfSig[k]) {
        ok = false;
        break;
      }
    }
    if (ok) return ImportKind.pdf;
  }
  return null;
}

/// El archivo no es un `.vynote`, PDF, PNG ni JPG (o está roto: PDF sin páginas, imagen que no se decodifica).
class UnsupportedImportException implements Exception {
  const UnsupportedImportException();
  @override
  String toString() => 'UnsupportedImportException';
}

/// Crea un cuaderno nuevo con el archivo [fileName] ([bytes]) y lo deja guardado en disco (NO lo agrega al índice: eso
/// lo hace quien llama). Un PDF o una imagen dan un cuaderno con una hoja por página, llamado como el archivo sin
/// extensión (único contra [taken]); un `.vynote` conserva su nombre. Tira [UnsupportedImportException] si no se puede
/// importar, sin dejar nada en disco.
Future<Notebook> importFileAsNotebook(
  Storage store,
  Uint8List bytes,
  String fileName, {
  required Set<String> taken,
  String? folder,
  void Function(int page)? onPage,
}) async {
  final kind = sniffImport(bytes);
  if (kind == null) throw const UnsupportedImportException();
  if (kind == ImportKind.vynote) return importNotebookBytes(store, bytes, taken: taken, folder: folder);

  final base = fileName.replaceFirst(RegExp(r'\.(pdf|png|jpe?g|vynote|opennote)$', caseSensitive: false), '').trim();
  final name = uniqueName(base.isEmpty ? 'Cuaderno' : base, taken);

  final List<(SheetMeta, SheetContent)> sheets;
  if (kind == ImportKind.pdf) {
    sheets = await pdfSheets(store, bytes, name, titled: false, onPage: onPage);
  } else {
    sheets = await _imageSheet(store, bytes, kind == ImportKind.png ? 'png' : 'jpg');
    onPage?.call(1);
  }
  if (sheets.isEmpty) throw const UnsupportedImportException();

  // Notebook.create trae una hoja vacía: se arma el doc con las hojas nuevas y se saca esa
  final nb = Notebook.create(name)
    ..folder = folder
    ..touch();
  final doc = NotebookDoc(nb);
  for (var i = 0; i < sheets.length; i++) {
    doc.insertSheet(i, meta: sheets[i].$1, content: sheets[i].$2);
  }
  doc.deleteSheet(sheets.length); // la hoja vacía original quedó al final
  await store.saveNotebook(doc);
  return nb;
}

/// Una hoja en blanco con la imagen [bytes] (PNG o JPG) centrada y entera, respetando la proporción.
Future<List<(SheetMeta, SheetContent)>> _imageSheet(Storage store, Uint8List bytes, String ext) async {
  final file = await store.addMedia(bytes, ext);
  try {
    final img = await decodeImage(bytes);
    final iw = img.width.toDouble(), ih = img.height.toDouble();
    img.dispose();
    var w = kW, h = kW * ih / iw;
    if (h > kSheetH) {
      h = kSheetH;
      w = kSheetH * iw / ih;
    }
    final it = Item(newId('i'), 'image', (kW - w) / 2, (kSheetH - h) / 2, w, h, file: file);
    return [(SheetMeta(newId('h'), bg: 'blank'), SheetContent(items: [it]))];
  } catch (_) {
    try {
      await store.media(file).delete(); // no queda el archivo huérfano
    } catch (_) {
      // de mejor esfuerzo
    }
    throw const UnsupportedImportException();
  }
}
