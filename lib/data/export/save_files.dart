part of '../export.dart';

/// Cambia los caracteres que no se permiten en nombres de archivo.
String safeFileName(String name) => name.replaceAll(RegExp(r'[\\/:*?"<>|]'), '-');

/// Abre el selector del sistema para elegir carpeta y nombre, y guarda el PDF.
/// Devuelve false si el usuario canceló. Es una variable para que los tests la reemplacen (no pueden manejar el diálogo
/// del sistema).
Future<bool> Function(Uint8List bytes, String name) savePdf = (bytes, name) async {
  final safe = safeFileName(name).trim();
  final uri = await FilePicker.saveFile(
    dialogTitle: exportTexts.savePdf,
    fileName: '${safe.isEmpty ? exportTexts.notebook : safe}.pdf',
    bytes: bytes,
    mimeType: 'application/pdf',
  );
  return uri != null;
};

/// Guarda la hoja [sheet] como PNG, preguntando dónde. Devuelve false si el usuario canceló.
Future<bool> saveSheetPng(Storage store, NotebookDoc doc, int sheet, String name, {bool background = true}) async {
  final (src, i) = await sheetSource(store, doc, sheet);
  final images = await loadImages(store, src, sheet: i, background: background);
  final Uint8List png;
  try {
    png = await renderSheetPng(src, i, images: images, background: background);
  } finally {
    for (final img in images.values) {
      img.dispose();
    }
  }
  final uri = await FilePicker.saveFile(
    dialogTitle: exportTexts.saveImage,
    fileName: safeFileName('$name.png'),
    bytes: png,
    mimeType: 'image/png',
  );
  return uri != null;
}

/// Cada hoja como PNG, de a una (no carga todo en memoria), con el nombre de archivo que le toca:
/// "`cuaderno` - hoja 01.png" (ceros según la cantidad); si el cuaderno tiene más de una sección lleva la sección:
/// "`cuaderno` - `sección` - hoja 01.png" (el número es el de la hoja dentro de su sección). Los nombres no se pisan.
/// [sections]: ids de las secciones a incluir (todas si es null). [onProgress] recibe (hechas, total) antes de cada hoja.
/// Si [cancelled] da true entre hoja y hoja, el flujo termina sin dar las que faltan.
Stream<({String name, Uint8List png})> notebookPngs(
  Storage store,
  NotebookDoc doc, {
  Set<String>? sections,
  void Function(int, int)? onProgress,
  bool Function()? cancelled,
  bool background = true,
}) async* {
  final safe = safeFileName(doc.nb.name).trim();
  final name = safe.isEmpty ? exportTexts.notebook : safe;
  if (doc.nb.canvas) {
    // lienzo infinito: una imagen por página con contenido
    final multi = doc.nb.sections.length > 1, used = <String>{};
    await for (final p in canvasPagePngs(
      store,
      doc,
      sections: sections,
      onProgress: onProgress,
      cancelled: cancelled,
      background: background,
    )) {
      final sec = safeFileName(p.section.name).trim();
      final base =
          '$name - ${multi ? '${sec.isEmpty ? exportTexts.section : sec} - ' : ''}${exportTexts.page} ${'${p.n + 1}'.padLeft(2, '0')}';
      var file = base;
      for (var c = 2; !used.add(file); c++) {
        file = '$base ($c)';
      }
      yield (name: '$file.png', png: p.png);
    }
    return;
  }
  final refs = exportSheets(doc.nb, sections: sections);
  final n = refs.length;
  final most = refs.fold<int>(1, (m, e) => e.list.length > m ? e.list.length : m);
  final width = '$most'.length < 2 ? 2 : '$most'.length;
  final multi = doc.nb.sections.length > 1;
  final used = <String>{};
  for (var d = 0; d < n; d++) {
    final e = refs[d], k = e.k;
    if (cancelled?.call() ?? false) return;
    onProgress?.call(d, n);
    final (src, i) = await exportSource(store, doc, e);
    final images = await loadImages(store, src, sheet: i, background: background);
    final Uint8List png;
    try {
      png = await renderSheetPng(src, i, images: images, background: background);
    } finally {
      for (final img in images.values) {
        img.dispose();
      }
    }
    final sec = safeFileName(e.section.name).trim();
    final base =
        '$name - ${multi ? '${sec.isEmpty ? exportTexts.section : sec} - ' : ''}${exportTexts.sheet} ${'${k + 1}'.padLeft(width, '0')}';
    var file = base;
    for (var c = 2; !used.add(file); c++) {
      file = '$base ($c)'; // dos secciones con el mismo nombre: no se pisan
    }
    yield (name: '$file.png', png: png);
  }
  onProgress?.call(n, n);
}

/// Un PNG por hoja ([notebookPngs]). Con varias hojas arma un ZIP; con una sola devuelve el PNG directo (`zip` falso).
/// [onProgress] recibe (hechas, total). Si [cancelled] da true entre hoja y hoja, devuelve null.
Future<({Uint8List bytes, bool zip})?> buildNotebookPngs(
  Storage store,
  NotebookDoc doc, {
  void Function(int, int)? onProgress,
  bool Function()? cancelled,
  Set<String>? sections,
  bool background = true,
}) async {
  final n = doc.nb.canvas ? -1 : exportSheets(doc.nb, sections: sections).length;
  final zip = Archive();
  Uint8List? single;
  await for (final p in notebookPngs(
    store,
    doc,
    sections: sections,
    onProgress: onProgress,
    cancelled: cancelled,
    background: background,
  )) {
    single = p.png;
    zip.add(ArchiveFile.bytes(p.name, p.png));
  }
  if (n >= 0 && zip.length < n) return null; // se canceló
  if (n < 0 && (cancelled?.call() ?? false)) return null;
  if (zip.length == 1 && single != null) return (bytes: single, zip: false);
  return (bytes: Uint8List.fromList(ZipEncoder().encode(zip)), zip: true);
}

/// Guarda lo de [buildNotebookPngs] (un `.zip`, o un `.png` si [zip] es falso), preguntando dónde.
/// Es una variable para que los tests la reemplacen. Falso si el usuario canceló.
Future<bool> Function(Uint8List bytes, String name, bool zip) saveImages = (bytes, name, zip) async {
  final safe = safeFileName(name).trim();
  final uri = await FilePicker.saveFile(
    dialogTitle: exportTexts.saveImages,
    fileName: '${safe.isEmpty ? exportTexts.notebook : safe}.${zip ? 'zip' : 'png'}',
    bytes: bytes,
    mimeType: zip ? 'application/zip' : 'image/png',
  );
  return uri != null;
};

/// Abre el selector del sistema para elegir carpeta y nombre, y guarda el `.vynote`. Falso si el usuario canceló.
/// Es una variable para que los tests la reemplacen (no pueden manejar el diálogo del sistema).
Future<bool> Function(Uint8List bytes, String name) saveVynote = (bytes, name) async {
  final safe = safeFileName(name).trim();
  final uri = await FilePicker.saveFile(
    dialogTitle: exportTexts.saveNotebook,
    fileName: '${safe.isEmpty ? exportTexts.notebook : safe}.vynote',
    bytes: bytes,
    mimeType: 'application/octet-stream',
  );
  return uri != null;
};

/// Abre el selector del sistema para guardar el mapa conceptual del índice: [fileName] ya lleva la extensión (`.png` o
/// `.mm`). Falso si el usuario canceló. Es una variable para que los tests la reemplacen.
Future<bool> Function(Uint8List bytes, String fileName, String mimeType) saveMindMap =
    (bytes, fileName, mimeType) async {
      final uri = await FilePicker.saveFile(
        dialogTitle: exportTexts.saveMindMap,
        fileName: fileName,
        bytes: bytes,
        mimeType: mimeType,
      );
      return uri != null;
    };
