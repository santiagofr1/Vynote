import 'dart:math';
import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:archive/archive.dart';
import 'package:file_picker/file_picker.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

import '../core/domain/domain.dart';
import '../data/storage.dart';
import '../rendering/pdf_pages.dart';
import '../rendering/sheet_render.dart';
import '../rendering/text_layout.dart';
import 'export_raster.dart';

part 'export/save_files.dart';

/// Resolución de cada hoja exportada (ancho en píxeles): ~200 ppp en A4.
const _pxWidth = 1654.0;

/// Una hoja a exportar: su lugar [k] dentro de las hojas [list] de su sección [section].
typedef ExportSheet = ({Section section, int k, List<SheetMeta> list});

/// Las hojas a exportar, en el orden de las secciones. [sections]: ids de las secciones a incluir (todas si es null);
/// [only]: índices de hojas de la sección ABIERTA (si se da, se exporta solo eso y [sections] no cuenta).
List<ExportSheet> exportSheets(Notebook nb, {Set<String>? sections, List<int>? only}) {
  if (only != null) {
    return [
      for (var k = 0; k < nb.sheets.length; k++)
        if (only.contains(k)) (section: nb.activeSection, k: k, list: nb.sheets),
    ];
  }
  return [
    for (final s in nb.sections)
      if (sections == null || sections.contains(s.id))
        for (var k = 0; k < nb.sheetsOf(s.id).length; k++) (section: s, k: k, list: nb.sheetsOf(s.id)),
  ];
}

/// Un link de una hoja exportada, en unidades de la hoja (origen arriba a la izquierda de ESA hoja). Lleva a una web
/// ([url]), a una hoja del PDF ([sheetId]) o a una página de un PDF importado ([pdfKey], `archivo#página`: se
/// resuelve a una hoja cuando ya se sabe cuáles hojas hay).
typedef _PdfLink = ({ui.Rect rect, String? url, String? sheetId, String? pdfKey});

/// Los links de la hoja [sheet] de [doc]: los de Vynote y los que traen las páginas de PDF importadas que hay en ella.
/// Los links a otro cuaderno no se exportan.
Future<List<_PdfLink>> _sheetLinks(Storage store, NotebookDoc doc, int sheet) async {
  final out = <_PdfLink>[];
  final top = sheet * kSheetStep, area = ui.Rect.fromLTWH(0, top, kW, kSheetH), shift = ui.Offset(0, -top);
  for (final it in doc.items.values) {
    if (!area.contains(it.rect.center) && it.type != 'pdf') continue;
    if (it.type == 'link') {
      switch (parseLink(it.text)) {
        case LinkWeb(:final uri):
          out.add((rect: it.rect.shift(shift), url: uri.toString(), sheetId: null, pdfKey: null));
        case LinkSheet(:final id):
          out.add((rect: it.rect.shift(shift), url: null, sheetId: id, pdfKey: null));
        case _:
          break;
      }
    } else if (it.type == 'pdf' && it.file != null && it.rect.overlaps(area)) {
      try {
        final f = store.media(it.file!);
        if (!await f.exists()) continue;
        final sizes = await pdfPages.pageSizes(f);
        if (it.page >= sizes.length) continue;
        for (final l in await pdfPages.links(f, it.page)) {
          final url = l.url, dest = l.dest;
          final isWeb = url != null && (url.scheme == 'http' || url.scheme == 'https' || url.scheme == 'mailto');
          if (!isWeb && dest == null) continue;
          for (final r in l.rects) {
            final rr = itemRectForPdfRect(it, r.left, r.top, r.right, r.bottom, sizes[it.page]).shift(shift);
            if (isWeb) {
              out.add((rect: rr, url: url.toString(), sheetId: null, pdfKey: null));
            } else {
              out.add((rect: rr, url: null, sheetId: null, pdfKey: '${it.file}#${dest!.pageNumber - 1}'));
            }
          }
        }
      } catch (_) {
        // los links de un PDF roto no impiden exportar
      }
    }
  }
  return out;
}

/// Lo que se sabe de una hoja ya dibujada, para armar su página del PDF.
typedef _PagePlan = ({String id, SheetMeta meta, PdfRaster raster, List<_PdfLink> links, List<String> pdfKeys});

/// La preferencia recordada de exportar con el fondo de la hoja (prefs.json, 'exportBg'); por defecto sí.
// espera los guardados en curso: si se acaba de cambiar el interruptor y se exporta enseguida, vale lo nuevo
Future<bool> exportBackgroundPref(Storage store) async => (await store.loadPrefsSettled())?['exportBg'] != false;

/// Arma el PDF del cuaderno: una página del tamaño de cada hoja, cada una con su fondo y su papel. Las secciones elegidas
/// ([sections], todas si es null) van una atrás de la otra, en su orden. Los links (de Vynote y de los PDF importados)
/// siguen andando: a una web, o a otra hoja que esté en el PDF.
/// [only]: índices de las hojas de la sección abierta a incluir. [onProgress] recibe (hechas, total).
Future<Uint8List> buildNotebookPdf(
  Storage store,
  NotebookDoc nb, {
  void Function(int, int)? onProgress,
  List<int>? only,
  Set<String>? sections,
  bool background = true,
}) async {
  final pdf = pw.Document(title: nb.nb.name, creator: 'Vynote');
  if (nb.nb.canvas) {
    // lienzo infinito: se parte en páginas de ancho A4 (solo las que tienen algo)
    await for (final p in _canvasPageRenders(
      store,
      nb,
      renderSheetPdfRaster,
      sections: sections,
      onProgress: onProgress,
      background: background,
    )) {
      pdf.addPage(
        pw.Page(
          pageFormat: const PdfPageFormat(
            kA4WidthMm * PdfPageFormat.mm,
            kA4WidthMm * kSheetStep / kW * PdfPageFormat.mm,
          ),
          margin: pw.EdgeInsets.zero,
          build: (_) => _SheetImage(p.out),
        ),
      );
    }
    return pdf.save();
  }
  final sheets = exportSheets(nb.nb, sections: sections, only: only);
  final plans = <_PagePlan>[];
  var done = 0;
  for (final e in sheets) {
    // las hojas sin cargar se leen de disco de a una y se sueltan: el PDF no necesita todo el cuaderno en memoria
    final (src, i) = await exportSource(store, nb, e);
    final images = await loadImages(store, src, sheet: i, background: background);
    final PdfRaster raster;
    try {
      raster = await renderSheetPdfRaster(src, i, images: images, background: background);
    } finally {
      for (final img in images.values) {
        img.dispose();
      }
    }
    final links = await _sheetLinks(store, src, i);
    final area = ui.Rect.fromLTWH(0, i * kSheetStep, kW, kSheetH);
    final pdfKeys = [
      for (final it in src.items.values)
        if (it.type == 'pdf' && it.file != null && area.contains(it.rect.center)) '${it.file}#${it.page}',
    ];
    final m = src.sheets[i];
    plans.add((id: m.id, meta: m, raster: raster, links: links, pdfKeys: pdfKeys));
    onProgress?.call(++done, sheets.length);
  }
  // a qué hoja del PDF va cada página de un PDF importado, y cuáles hojas hay (un link solo va a una que esté)
  final sheetOfPdfPage = <String, String>{};
  for (final p in plans) {
    for (final k in p.pdfKeys) {
      sheetOfPdfPage.putIfAbsent(k, () => p.id);
    }
  }
  final present = {for (final p in plans) p.id};
  for (final p in plans) {
    final m = p.meta;
    final w = paperWidthMm(m.size) * PdfPageFormat.mm, h = paperHeightMm(m.size) * PdfPageFormat.mm;
    final kx = w / kW, ky = h / kSheetH;
    final over = <pw.Widget>[];
    for (final l in p.links) {
      final r = l.rect.intersect(const ui.Rect.fromLTWH(0, 0, kW, kSheetH));
      if (r.width < 1 || r.height < 1) continue;
      final box = pw.SizedBox(width: r.width * kx, height: r.height * ky);
      final dest = l.sheetId ?? (l.pdfKey == null ? null : sheetOfPdfPage[l.pdfKey]);
      final pw.Widget? link = l.url != null
          ? pw.UrlLink(destination: l.url!, child: box)
          : (dest != null && present.contains(dest) ? pw.Link(destination: 'sheet-$dest', child: box) : null);
      if (link != null) over.add(pw.Positioned(left: r.left * kx, top: r.top * ky, child: link));
    }
    pdf.addPage(
      pw.Page(
        pageFormat: PdfPageFormat(w, h),
        margin: pw.EdgeInsets.zero,
        build: (_) => pw.Anchor(
          name: 'sheet-${p.id}',
          child: pw.Stack(
            fit: pw.StackFit.expand,
            children: [
              _SheetImage(p.raster),
              ...over,
            ],
          ),
        ),
      ),
    );
  }
  return pdf.save();
}

/// Páginas en que se parte un lienzo al exportar: celdas de [kW] x [kSheetStep] (ancho A4) recorridas por filas, y solo
/// las que tienen algo (algún trazo, texto o elemento que las toque). Si todo está vacío, una página (la primera).
List<ui.Rect> canvasPages(NotebookDoc doc) {
  final cols = max(1, (doc.width / kW).ceil());
  final rects = <ui.Rect>[
    for (var k = 0; k < doc.sheetCount; k++)
      for (var c = 0; c < cols; c++) ui.Rect.fromLTWH(c * kW, k * kSheetStep, kW, kSheetStep),
  ];
  final used = <ui.Rect>[
    for (final r in rects)
      if (doc.strokes.values.any((s) => s.bounds.overlaps(r)) ||
          doc.items.values.any((i) => i.rect.overlaps(r)) ||
          doc.texts.values.any((t) => t.text.trim().isNotEmpty && textBounds(t, doc.lineAt(t.y)).overlaps(r)))
        r,
  ];
  return used.isEmpty ? [rects.first] : used;
}

/// El documento completo de la sección [section] de un lienzo (las hojas sin cargar se leen de disco), para partirlo
/// en páginas. Es del mismo cuaderno pero suelto: no toca el documento abierto.
Future<NotebookDoc> canvasSectionDoc(Storage store, NotebookDoc doc, Section section) async {
  final metas = doc.nb.sheetsOf(section.id);
  final active = section.id == doc.nb.activeSection.id;
  final contents = <SheetContent>[];
  for (final m in metas) {
    contents.add(
      active && doc.isLoaded(m.id)
          ? (doc.splitSheets({m.id})[m.id] ?? SheetContent())
          : await store.readSheetContent(doc.nb, m),
    );
  }
  return NotebookDoc.fromSheets(Notebook('', '', sheets: metas, canvas: true, canvasW: doc.nb.canvasW), contents);
}

/// Cada página (con contenido) de las secciones elegidas de un lienzo, ya dibujada como PNG, de a una.
/// [onProgress] recibe (hechas, total).
Stream<({Section section, int n, Uint8List png})> canvasPagePngs(
  Storage store,
  NotebookDoc doc, {
  Set<String>? sections,
  void Function(int, int)? onProgress,
  bool Function()? cancelled,
  bool background = true,
}) => _canvasPageRenders(
  store,
  doc,
  renderSheetPng,
  sections: sections,
  onProgress: onProgress,
  cancelled: cancelled,
  background: background,
).map((p) => (section: p.section, n: p.n, png: p.out));

/// Como [canvasPagePngs], con lo que arme [render] de cada página (el PNG o la imagen del PDF).
Stream<({Section section, int n, T out})> _canvasPageRenders<T>(
  Storage store,
  NotebookDoc doc,
  Future<T> Function(NotebookDoc doc, int sheet, {Map<String, ui.Image>? images, ui.Rect? region, bool background})
  render, {
  Set<String>? sections,
  void Function(int, int)? onProgress,
  bool Function()? cancelled,
  bool background = true,
}) async* {
  final secs = [
    for (final s in doc.nb.sections)
      if (sections == null || sections.contains(s.id)) s,
  ];
  var total = 0, done = 0;
  for (final s in secs) {
    total += canvasPages(await canvasSectionDoc(store, doc, s)).length;
  }
  for (final s in secs) {
    final sdoc = await canvasSectionDoc(store, doc, s);
    final pages = canvasPages(sdoc);
    for (var i = 0; i < pages.length; i++) {
      if (cancelled?.call() ?? false) return;
      onProgress?.call(done, total);
      final images = await loadImages(store, sdoc, region: pages[i], background: background);
      try {
        yield (
          section: s,
          n: i,
          out: await render(sdoc, 0, images: images, region: pages[i], background: background),
        );
      } finally {
        for (final img in images.values) {
          img.dispose();
        }
      }
      done++;
    }
  }
  onProgress?.call(total, total);
}

/// De dónde dibujar la hoja [k] de [nb]: el propio documento si está cargada; si no, un documento chico con la hoja
/// de arriba (de memoria o de disco: lo que se le pasa de largo cae en esta) y esta, leída de disco. Devuelve el
/// documento y el índice de la hoja en él. Lo que esté sin guardar de una hoja cargada se ve igual.
Future<(NotebookDoc, int)> sheetSource(Storage store, NotebookDoc nb, int k) async {
  if (nb.isLoadedAt(k)) return (nb, k);
  final metas = [if (k > 0) nb.sheets[k - 1], nb.sheets[k]];
  final contents = <SheetContent>[];
  for (final m in metas) {
    contents.add(
      nb.isLoaded(m.id) ? (nb.splitSheets({m.id})[m.id] ?? SheetContent()) : await store.readSheetContent(nb.nb, m),
    );
  }
  return (NotebookDoc.fromSheets(Notebook('', '', sheets: metas), contents), metas.length - 1);
}

/// Como [sheetSource] pero para una hoja de [exportSheets]: si es de la sección abierta sale del documento; si es de
/// otra sección, de disco (con la de arriba de SU sección, por si un trazo se pasa).
Future<(NotebookDoc, int)> exportSource(Storage store, NotebookDoc doc, ExportSheet e) async {
  if (e.section.id == doc.nb.activeSection.id) return sheetSource(store, doc, e.k);
  final metas = [if (e.k > 0) e.list[e.k - 1], e.list[e.k]];
  final contents = [for (final m in metas) await store.readSheetContent(doc.nb, m)];
  return (NotebookDoc.fromSheets(Notebook('', '', sheets: metas), contents), metas.length - 1);
}

/// Imágenes insertadas en [doc] (solo las de la hoja [sheet] si se da), decodificadas, por nombre de archivo
/// (las que faltan se saltean). Las páginas de PDF van por [pdfImageKey], dibujadas al ancho de la salida.
Future<Map<String, ui.Image>> loadImages(
  Storage store,
  NotebookDoc doc, {
  int? sheet,
  ui.Rect? region,
  bool background = true,
}) async {
  final images = <String, ui.Image>{};
  for (final m
      in region != null
          ? const <SheetMeta>[]
          : sheet != null
          ? [doc.sheets[sheet]]
          : doc.sheets) {
    if (!background || m.bg != 'image' || m.image == null) continue;
    final key = bgImageKey(m.image!), f = store.media(m.image!);
    if (!images.containsKey(key) && await f.exists()) images[key] = await decodeImage(await f.readAsBytes());
  }
  for (final it in doc.items.values) {
    if (region != null && !it.rect.overlaps(region)) continue;
    if (sheet != null && !it.rect.overlaps(doc.bandRect(sheet))) continue;
    if (it.type == 'pdf' && it.file != null) {
      final key = pdfImageKey(it);
      final f = store.media(it.file!);
      if (!images.containsKey(key) && await f.exists()) {
        final img = await pdfPages.page(f, it.page, pdfPixelWidth(it.w * _pxWidth / kW));
        if (img != null) images[key] = img;
      }
    } else if (it.type == 'image' && it.file != null && !images.containsKey(it.file)) {
      final f = store.media(it.file!);
      if (await f.exists()) images[it.file!] = await decodeImage(await f.readAsBytes());
    }
  }
  return images;
}

/// Las imágenes de la hoja [sheet] de [doc] para una miniatura de [pxWidth] px de ancho (como [loadImages] pero a ese
/// tamaño y no al completo: son muchas tarjetas). Quien la pide libera las imágenes que recibe. Sin imágenes ni PDF en la
/// hoja devuelve `{}` sin tocar el disco.
Future<Map<String, ui.Image>> loadThumbImages(Storage store, NotebookDoc doc, int sheet, double pxWidth) async {
  final images = <String, ui.Image>{};
  final sheetRect = ui.Rect.fromLTWH(
    0,
    sheet * kSheetStep,
    kW,
    kSheetH,
  ); // la miniatura es siempre de la hoja (o franja) tal cual
  final bgm = doc.sheets[sheet];
  if (bgm.bg == 'image' && bgm.image != null) {
    try {
      final f = store.media(bgm.image!);
      if (await f.exists()) {
        final codec = await ui.instantiateImageCodec(await f.readAsBytes(), targetWidth: max(1, pxWidth.ceil()));
        images[bgImageKey(bgm.image!)] = (await codec.getNextFrame()).image;
        codec.dispose();
      }
    } catch (_) {
      // un fondo roto no impide ver el resto de la miniatura
    }
  }
  for (final it in doc.items.values) {
    if (it.file == null || (it.type != 'pdf' && it.type != 'image') || !it.rect.overlaps(sheetRect)) continue;
    final w = it.w * pxWidth / kW;
    final key = it.type == 'pdf' ? pdfImageKey(it) : it.file!;
    if (images.containsKey(key)) continue;
    final f = store.media(it.file!);
    try {
      if (!await f.exists()) continue;
      if (it.type == 'pdf') {
        final img = await pdfPages.page(f, it.page, pdfPixelWidth(w));
        if (img != null) images[key] = img;
      } else {
        final codec = await ui.instantiateImageCodec(await f.readAsBytes(), targetWidth: max(1, w.ceil()));
        images[key] = (await codec.getNextFrame()).image;
        codec.dispose();
      }
    } catch (_) {
      // una imagen rota no impide ver el resto de la miniatura
    }
  }
  return images;
}

Future<ui.Image> decodeImage(Uint8List bytes) async {
  final codec = await ui.instantiateImageCodec(bytes);
  return (await codec.getNextFrame()).image;
}

/// [region]: página de un lienzo (ver [paintSheet]); el PNG tiene el mismo ancho y el alto proporcional.
Future<Uint8List> renderSheetPng(
  NotebookDoc doc,
  int sheet, {
  Map<String, ui.Image>? images,
  ui.Rect? region,
  bool background = true,
}) => _renderSheet(doc, sheet, opaquePng, images: images, region: region, background: background);

/// Como [renderSheetPng], pero lista para una página del PDF (ver [PdfRaster]).
Future<PdfRaster> renderSheetPdfRaster(
  NotebookDoc doc,
  int sheet, {
  Map<String, ui.Image>? images,
  ui.Rect? region,
  bool background = true,
}) => _renderSheet(doc, sheet, pdfRaster, images: images, region: region, background: background);

/// Dibuja la hoja y le pasa sus píxeles RGBA a [finish] (que arma el PNG o la imagen del PDF).
Future<T> _renderSheet<T>(
  NotebookDoc doc,
  int sheet,
  Future<T> Function(Uint8List rgba, int w, int h) finish, {
  Map<String, ui.Image>? images,
  ui.Rect? region,
  bool background = true,
}) async {
  const k = _pxWidth / kW;
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec);
  c.scale(k);
  paintSheet(c, doc, sheet, k, images: images, region: region, background: background);
  final w = _pxWidth.round(), h = ((region?.height ?? kSheetH) * k).round();
  // los píxeles se leen con cuidado (ver [rasterizeStable]): el PNG directo del motor salía roto en algunas tablets
  return finish(await rasterizeStable(rec.endRecording(), w, h), w, h);
}

/// La imagen de una hoja ([PdfRaster]) ocupando todo su lugar en la página. Escribe en el PDF los píxeles ya
/// comprimidos tal cual, en vez de pasarlos por `pw.Image`, que necesita un PNG para volver a decodificarlo. Usa
/// `PdfImage.jpegStream` (la única forma pública de dar los bytes de una imagen ya armados) cambiándole el filtro: es
/// una imagen RGB /FlateDecode, igual a la que el paquete armaba a partir del PNG.
class _SheetImage extends pw.Widget {
  _SheetImage(this.r);

  final PdfRaster r;

  @override
  void layout(pw.Context context, pw.BoxConstraints constraints, {bool parentUsesSize = false}) {
    box = PdfRect.fromPoints(PdfPoint.zero, constraints.biggest);
  }

  @override
  void paint(pw.Context context) {
    super.paint(context);
    final img = PdfImage.jpegStream(
      context.document,
      width: r.w,
      height: r.h,
      length: r.deflated.length,
      write: (out) => out.putBytes(r.deflated),
    );
    img.params['/Filter'] = const PdfName('/FlateDecode');
    img.params.values.remove('/Intent');
    final b = box!;
    context.canvas.drawImage(img, b.left, b.bottom, b.width, b.height);
  }
}

/// Textos de los archivos que se exportan y de los diálogos de guardado del sistema. La app los cambia al idioma
/// elegido (ver `VynoteApp`); por defecto, español.
class ExportTexts {
  const ExportTexts({
    this.notebook = 'Cuaderno',
    this.folder = 'Carpeta',
    this.section = 'Sección',
    this.page = 'página',
    this.sheet = 'hoja',
    this.savePdf = 'Guardar PDF',
    this.saveImage = 'Guardar imagen',
    this.saveImages = 'Guardar imágenes',
    this.saveNotebook = 'Guardar cuaderno',
    this.saveFolder = 'Guardar carpeta',
    this.saveMindMap = 'Guardar mapa conceptual',
  });
  final String notebook,
      folder,
      section,
      page,
      sheet,
      savePdf,
      saveImage,
      saveImages,
      saveNotebook,
      saveFolder,
      saveMindMap;
}

/// Los textos vigentes (ver [ExportTexts]).
ExportTexts exportTexts = const ExportTexts();
