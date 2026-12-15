// Casos de integración: pdf. Los registra app_test.dart (un solo arranque de la app para todos).

import 'dart:io';

import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/data/storage.dart';
import 'package:apuntes/features/editor/page_editor/page_editor.dart';
import 'package:apuntes/features/editor/page_editor/pdf_page_image.dart';
import 'package:apuntes/io/export.dart';
import 'package:apuntes/io/media_import.dart';
import 'package:apuntes/rendering/ink_layers.dart';
import 'package:apuntes/rendering/pdf_pages.dart';
import 'package:apuntes/rendering/text_flow.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:material_ui/material_ui.dart';
import 'package:pdf/pdf.dart' show PdfColor;
import 'package:pdf/widgets.dart' as pw;

import '../helpers.dart';
import '../tablet_sim.dart';

/// Registra los casos de pdf.
void pdfTests() {
  testWidgets('PDF: una hoja A4 por cada hoja del cuaderno, cada una con su papel', (t) async {
    final s = Storage(root: root);
    await s.init();
    final nb = Notebook.create('PDF');
    nb.sheets.addAll([nb.newSheet(), nb.newSheet()..bg = 'grid']); // 3 hojas
    final doc = NotebookDoc(nb);
    doc.texts['t1'] = TextBlock('t1', flowLeft('a4'), 44, flowWidth('a4'), 'Hola PDF');
    final bytes = await buildNotebookPdf(s, doc);
    expect(String.fromCharCodes(bytes.take(4)), '%PDF');
    // con pdfrx y no con Printing.raster: en Linux printing apaga pdfium (FPDF_DestroyLibrary) al terminar y deja
    // roto el pdfium que pdfrx ya tenía prendido; el próximo PDF tiraba abajo la app (segfault)
    final f = File('${root.path}/a4.pdf');
    final pages = (await t.runAsync(() async {
      await f.writeAsBytes(bytes);
      return pdfPages.pageSizes(f);
    }))!;
    expect(pages.length, 3);
    expect(pages.first.width / pages.first.height, closeTo(210 / 297, .02), reason: 'tamaño A4');
  });

  testWidgets(
    'PDF importado: 50 páginas en menos de 2 s, entran en la hoja que se ve, se dibujan y se exportan (rápido, sin imágenes)',
    (t) async {
      final pdfBytes = (await t.runAsync(() async {
        final d = pw.Document();
        for (var i = 1; i <= 50; i++) {
          d.addPage(
            pw.Page(
              margin: const pw.EdgeInsets.all(40),
              build: (_) => pw.Column(
                crossAxisAlignment: pw.CrossAxisAlignment.start,
                children: [
                  pw.Text('Tema $i', style: const pw.TextStyle(fontSize: 40, fontWeight: pw.FontWeight.bold)),
                  for (var k = 0; k < 20; k++)
                    pw.Paragraph(text: 'Linea $k de la pagina $i, con bastante texto para que se note.'),
                ],
              ),
            ),
          );
        }
        return Uint8List.fromList(await d.save());
      }))!;
      final savedPick = Pickers.pdf;
      addTearDown(() => Pickers.pdf = savedPick);
      Pickers.pdf = () async => (pdfBytes, 'Apuntes');
      await start(t);
      await createNotebook(t, 'PDF importado');
      final ed = editor(t);
      ed.doc.addSheet();
      ed.doc.addSheet();
      // un trazo en la hoja 2 (índice 1) para saber adónde va a parar
      final mark = Stroke('marca', 'pen', '#22211e', 2.6, [100, kSheetStep + 200, .5, 500, kSheetStep + 200, .5]);
      ed.doc.strokes[mark.id] = mark;
      ed.doc.markDirtyElement(mark);
      // ignore: invalid_use_of_protected_member
      ed.setState(() {});
      await settle(t, 600);
      ed.scrollToSheet(1, animate: false);
      await settle(t, 800);
      expect(ed.mostVisibleSheet, 1);
      final oldSheetId = ed.doc.sheets[1].id;
      expect(ed.doc.sheetCount, 3);

      final sw = Stopwatch()..start();
      await t.tap(find.byKey(const Key('insert')));
      await settle(t);
      await t.tap(find.text('PDF'));
      while (ed.doc.sheetCount < 53 && sw.elapsedMilliseconds < 10000) {
        await Future<void>.delayed(const Duration(milliseconds: 20));
        await t.pump();
      }
      final ms = sw.elapsedMilliseconds;
      debugPrint('PDFIMPORT 50 paginas: $ms ms');
      expect(ed.doc.sheetCount, 3 + 50);
      expect(ms, lessThan(2000), reason: 'importar no rasteriza nada');
      await settle(t, 600);

      // la primera página quedó EN la hoja que se veía; la que se veía (y la marca) se corrió al final del PDF
      final first = ed.doc.items.values.where((i) => ed.doc.sheetOfY(i.y) == 1).single;
      expect([first.type, first.page], ['pdf', 0]);
      expect(ed.doc.sheets[51].id, oldSheetId, reason: 'la hoja que se veía quedó después del PDF');
      expect(ed.doc.sheetOfY(ed.doc.strokes['marca']!.bounds.top), 51);
      final media = Directory('${root.path}/media').listSync().map((e) => e.path.split('/').last).toList();
      expect(media.where((n) => n.endsWith('.pdf')).length, 1, reason: 'un solo PDF para las 50 páginas');
      expect(media.where((n) => n.endsWith('.png')), isEmpty);

      // la página visible termina mostrando imagen
      final shown = find.descendant(of: find.byType(PdfPageImage), matching: find.byType(RawImage));
      final sw2 = Stopwatch()..start();
      while (shown.evaluate().isEmpty && sw2.elapsedMilliseconds < 3000) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await t.pump();
      }
      expect(shown, findsAtLeastNWidgets(1), reason: 'la página se dibuja a demanda');

      // exportar la hoja: la página sale dibujada (no todo blanco)
      final s = Storage(root: root);
      await s.init();
      final dark = await t.runAsync(() async {
        final images = await loadImages(s, ed.doc, sheet: 1);
        final png = await renderSheetPng(ed.doc, 1, images: images);
        for (final im in images.values) {
          im.dispose();
        }
        final img = await decodeImage(png);
        final px = (await img.toByteData())!.buffer.asUint8List();
        img.dispose();
        for (var i = 0; i < px.length; i += 4) {
          if (px[i] < 100 && px[i + 1] < 100 && px[i + 2] < 100) return true;
        }
        return false;
      });
      expect(dark, isTrue, reason: 'la hoja exportada trae el texto del PDF');

      await t.tap(find.byTooltip('Deshacer'));
      await settle(t, 800);
      expect(ed.doc.sheetCount, 3, reason: 'importar es un solo paso de deshacer');
    },
  );

  testWidgets('PDF importado: la miniatura del cuaderno en la biblioteca muestra la página (no queda en blanco)', (
    t,
  ) async {
    final pdfBytes = (await t.runAsync(() async {
      final d = pw.Document();
      d.addPage(
        pw.Page(
          margin: const pw.EdgeInsets.all(40),
          build: (_) => pw.Container(color: const PdfColor.fromInt(0xFF3B82F6), width: 400, height: 600),
        ),
      );
      return Uint8List.fromList(await d.save());
    }))!;
    final savedPick = Pickers.pdf;
    addTearDown(() => Pickers.pdf = savedPick);
    Pickers.pdf = () async => (pdfBytes, 'Azul');
    await start(t);
    await createNotebook(t, 'Miniatura PDF');
    await t.tap(find.byKey(const Key('insert')));
    await settle(t);
    await t.tap(find.text('PDF'));
    await settle(t, 1500);
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);

    // la miniatura pide la página de PDF a demanda: se espera a que aparezca algo que no sea papel blanco
    final card = find.byKey(const Key('nb-Miniatura PDF'));
    expect(card, findsOneWidget);
    final cover = find.descendant(of: card, matching: find.byType(RepaintBoundary)).first;
    var colored = false;
    final sw = Stopwatch()..start();
    while (!colored && sw.elapsedMilliseconds < 5000) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await t.pump();
      final b = t.renderObject<RenderRepaintBoundary>(cover);
      final data = await t.runAsync(() async {
        final img = await b.toImage();
        final bytes = (await img.toByteData())!;
        img.dispose();
        return bytes;
      });
      for (var i = 0; i < data!.lengthInBytes; i += 4) {
        final r = data.getUint8(i), g = data.getUint8(i + 1), bl = data.getUint8(i + 2);
        if (bl > r + 60 && bl > g) {
          colored = true; // hay azul: la página del PDF
          break;
        }
      }
    }
    expect(colored, isTrue, reason: 'la miniatura muestra la página del PDF importado, no un recuadro blanco');
  });

  testWidgets('PDF importado: la goma sobre la página pinta un corrector del color del fondo', (t) async {
    final pdfBytes = (await t.runAsync(() async {
      final d = pw.Document();
      d.addPage(
        pw.Page(
          pageTheme: pw.PageTheme(
            margin: const pw.EdgeInsets.all(40),
            buildBackground: (_) =>
                pw.FullPage(ignoreMargins: true, child: pw.Container(color: const PdfColor.fromInt(0xFFFFF0C0))),
          ),
          build: (_) => pw.Text('Tema 1', style: const pw.TextStyle(fontSize: 40)),
        ),
      );
      return Uint8List.fromList(await d.save());
    }))!;
    final savedPick = Pickers.pdf;
    addTearDown(() => Pickers.pdf = savedPick);
    Pickers.pdf = () async => (pdfBytes, 'Fondo');
    await start(t);
    await createNotebook(t, 'Goma en PDF');
    final ed = editor(t);
    await t.tap(find.byKey(const Key('insert')));
    await settle(t);
    await t.tap(find.text('PDF'));
    await settle(t, 1500);
    final pdf = ed.doc.items.values.firstWhere((i) => i.type == 'pdf');
    await settle(t, 800);

    // goma (punta de goma del lápiz) por el medio de la página, lejos del texto
    final toScreen = docToScreen(t);
    // a la altura del centro de lo que se ve (en horizontal la hoja A4 no entra entera en la pantalla)
    final cy = sheetCenter(t).dy;
    final a = Offset(toScreen(Offset(pdf.x + pdf.w * .2, 0)).dx, cy),
        b = Offset(toScreen(Offset(pdf.x + pdf.w * .8, 0)).dx, cy);
    final g = await t.startGesture(a, kind: PointerDeviceKind.invertedStylus);
    for (var i = 1; i <= 10; i++) {
      await g.moveTo(Offset.lerp(a, b, i / 10)!);
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await settle(t, 300);
    final covers = [
      for (final s in ed.doc.strokes.values)
        if (s.k == kCoverTip) s,
    ];
    expect(covers, hasLength(1), reason: 'la goma sobre el PDF deja un corrector');

    // el color real llega (primero es blanco) y es el del fondo
    final sw = Stopwatch()..start();
    while (ed.doc.strokes[covers.single.id]!.c == '#ffffff' && sw.elapsedMilliseconds < 5000) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await t.pump();
    }
    final cover = ed.doc.strokes[covers.single.id]!;
    expect(cover.c, isNot('#ffffff'));

    // exportada la hoja, el centro del trazo es del color del fondo
    final s = Storage(root: root);
    await s.init();
    final sheet = ed.doc.sheetOfY(pdf.y);
    final px = await t.runAsync(() async {
      final images = await loadImages(s, ed.doc, sheet: sheet);
      final png = await renderSheetPng(ed.doc, sheet, images: images);
      for (final im in images.values) {
        im.dispose();
      }
      final img = await decodeImage(png);
      final data = (await img.toByteData())!.buffer.asUint8List();
      final k = img.width / kW;
      final cx = (cover.pts[0] + cover.pts[cover.pts.length - 3]) / 2, cy = cover.pts[1] - sheet * kSheetStep;
      final i = ((cy * k).round() * img.width + (cx * k).round()) * 4;
      final out = [data[i], data[i + 1], data[i + 2]];
      img.dispose();
      return out;
    });
    final want = cover.color.toARGB32();
    expect(px![0], closeTo((want >> 16) & 0xFF, 6));
    expect(px[1], closeTo((want >> 8) & 0xFF, 6));
    expect(px[2], closeTo(want & 0xFF, 6));
    expect((px[0] - 0xFF).abs() + (px[2] - 0xFF).abs(), greaterThan(30), reason: 'no es blanco: es el fondo del PDF');
    await settle(t, 1000); // el color del corrector agenda un guardado: que termine antes de borrar la carpeta
  });

  testWidgets(
    'índice: la herramienta Título marca un renglón impreso de una página de PDF y lo sugiere del texto (issue #41)',
    (t) async {
      final pdfBytes = (await t.runAsync(() async {
        final d = pw.Document();
        d.addPage(
          pw.Page(
            margin: const pw.EdgeInsets.all(40),
            build: (_) => pw.Text('Capitulo Uno', style: const pw.TextStyle(fontSize: 40)),
          ),
        );
        return Uint8List.fromList(await d.save());
      }))!;
      final savedPick = Pickers.pdf;
      addTearDown(() => Pickers.pdf = savedPick);
      Pickers.pdf = () async => (pdfBytes, 'Libro');
      await start(t);
      await createNotebook(t, 'Indice PDF');
      final ed = editor(t);
      await t.tap(find.byKey(const Key('insert')));
      await settle(t);
      await t.tap(find.text('PDF'));
      await settle(t, 1500);
      final pdf = ed.doc.items.values.firstWhere((i) => i.type == 'pdf');
      await settle(t, 800);

      // recuadro sobre el renglón impreso (arriba de la página A4: 595 x 842 pt, texto entre los 40 y los 90 pt)
      await t.tap(find.byTooltip('Título para el índice'));
      await settle(t);
      final toScreen = docToScreen(t);
      await stylusDrag(
        t,
        toScreen(Offset(pdf.x + pdf.w * .03, pdf.y + pdf.h * .03)),
        toScreen(Offset(pdf.x + pdf.w * .9, pdf.y + pdf.h * .12)),
      );
      await settle(t, 800);
      expect(find.byKey(const Key('headingName')), findsOneWidget);
      expect(t.widget<TextField>(find.byKey(const Key('headingName'))).controller!.text, 'Capitulo Uno');
      await t.tap(find.byKey(const Key('headingOk')));
      await settle(t, 600);

      final h = ed.doc.sheets[ed.doc.sheetOfY(pdf.y)].heads.single;
      expect(h.ids, [pdf.id]);
      expect(h.box, isNotNull);
      expect(h.y, lessThan(pdf.h * .12), reason: 'la marca queda en el renglón, no arriba de toda la página');

      await t.tap(find.byKey(const Key('indexBtn')));
      await settle(t, 600);
      expect(find.byKey(Key('indexEntry-${h.id}')), findsOneWidget);
      expect(
        find.descendant(of: find.byKey(Key('indexEntry-${h.id}')), matching: find.text('Capitulo Uno')),
        findsOneWidget,
      );
    },
  );

  testWidgets('la página de un PDF no se selecciona ni se mueve con el dedo (issue #42)', (t) async {
    final pdfBytes = (await t.runAsync(() async {
      final d = pw.Document();
      d.addPage(pw.Page(build: (_) => pw.Text('Hola', style: const pw.TextStyle(fontSize: 40))));
      return Uint8List.fromList(await d.save());
    }))!;
    final savedPick = Pickers.pdf;
    addTearDown(() => Pickers.pdf = savedPick);
    Pickers.pdf = () async => (pdfBytes, 'Libro');
    await start(t);
    await createNotebook(t, 'Mover PDF');
    final ed = editor(t);
    await t.tap(find.byKey(const Key('insert')));
    await settle(t);
    await t.tap(find.text('PDF'));
    await settle(t, 1500);
    final pdf = ed.doc.items.values.firstWhere((i) => i.type == 'pdf');
    final x0 = pdf.x, y0 = pdf.y;
    final p = docToScreen(t);
    final c = p(Offset(pdf.x + pdf.w / 2, pdf.y + pdf.h / 2));

    // mantener con el dedo y arrastrar: la página no se mueve ni queda elegida
    final g = await t.startGesture(c, kind: PointerDeviceKind.touch);
    await t.pump(const Duration(milliseconds: 700));
    for (var i = 1; i <= 10; i++) {
      await g.moveTo(c + Offset(12.0 * i, 0));
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await settle(t, 400);
    expect((pdf.x, pdf.y), (x0, y0));
    expect(ed.selI, isEmpty);

    // con la herramienta seleccionar, un toque sobre el PDF tampoco lo elige
    await t.tap(find.byKey(const ValueKey('tool-select')));
    await settle(t);
    final g2 = await t.startGesture(c, kind: PointerDeviceKind.stylus);
    await t.pump(const Duration(milliseconds: 50));
    await g2.up();
    await settle(t, 300);
    expect(ed.selI, isEmpty);
    expect((pdf.x, pdf.y), (x0, y0));
  });

  testWidgets('resaltador sobre un PDF: el texto queda por encima y en la hoja exportada sigue negro', (t) async {
    final pdfBytes = (await t.runAsync(() async {
      final d = pw.Document();
      d.addPage(
        pw.Page(
          margin: const pw.EdgeInsets.all(40),
          build: (_) => pw.Align(
            alignment: pw.Alignment.topLeft,
            child: pw.Container(width: 400, height: 60, color: const PdfColor.fromInt(0xFF000000)),
          ),
        ),
      );
      return Uint8List.fromList(await d.save());
    }))!;
    final savedPick = Pickers.pdf;
    addTearDown(() => Pickers.pdf = savedPick);
    Pickers.pdf = () async => (pdfBytes, 'Resaltado');
    await start(t);
    await createNotebook(t, 'Resaltador en PDF');
    final ed = editor(t);
    await t.tap(find.byKey(const Key('insert')));
    await settle(t);
    await t.tap(find.text('PDF'));
    await settle(t, 1500);
    final pdf = ed.doc.items.values.firstWhere((i) => i.type == 'pdf');
    final shown = find.descendant(of: find.byType(PdfPageImage), matching: find.byType(RawImage));
    final sw0 = Stopwatch()..start();
    while (shown.evaluate().isEmpty && sw0.elapsedMilliseconds < 5000) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await t.pump();
    }
    await settle(t, 800);

    // el rectángulo negro va de (40, 40) a (440, 100) puntos de una página A4 (595 x 842); línea horizontal por su borde de abajo
    final sx = pdf.w / 595, sy = pdf.h / 842;
    final edgeY = pdf.y + 100 * sy;
    final x0 = pdf.x + 140 * sx, x1 = pdf.x + 340 * sx;
    await t.tap(find.byKey(const ValueKey('tool-hl')));
    await settle(t);
    final toScreen = docToScreen(t);
    final a = toScreen(Offset(x0, edgeY)), b = toScreen(Offset(x1, edgeY));

    // lo que se ve en pantalla (el boundary que envuelve al editor, 1 px por px lógico) en un punto de la pantalla
    Future<List<int>> pantalla(Offset onBlack, Offset onWhite) async {
      final boundary = t.renderObject<RenderRepaintBoundary>(
        find.ancestor(of: find.byType(PageEditor), matching: find.byType(RepaintBoundary)).first,
      );
      final res = await t.runAsync(() async {
        final image = await boundary.toImage();
        final data = (await image.toByteData())!;
        List<int> at(Offset g) {
          final l = boundary.globalToLocal(g);
          final i = (l.dy.round() * image.width + l.dx.round()) * 4;
          return [data.getUint8(i), data.getUint8(i + 1), data.getUint8(i + 2)];
        }

        final out = [...at(onBlack), ...at(onWhite)];
        image.dispose();
        return out;
      });
      return res!;
    }

    void amarilloSobreBlanco(List<int> p, String cuando) {
      expect(
        p.sublist(0, 3),
        everyElement(lessThan(60)),
        reason: 'en pantalla $cuando: el negro del PDF queda por encima ($p)',
      );
      expect(p[3], greaterThan(170), reason: 'en pantalla $cuando: sobre el blanco se ve amarillo ($p)');
      expect(p[4], greaterThan(170), reason: '$p');
      expect(p[5], lessThan(p[3] - 40), reason: '$p');
    }

    // el trazo mide 22: cubre 11 hacia cada lado del borde; se mira en el medio del tramo
    final mid = Offset.lerp(a, b, .5)!;
    final up = Offset(0, 5 * ed.scale);
    // antes de trazar, la página tiene que verse ya en esos dos puntos (negro arriba del borde, blanco abajo); con la
    // tablet cargada después de muchos casos, la imagen de la página puede tardar más
    var base = await pantalla(mid - up, mid + up);
    bool listo(List<int> p) => p.sublist(0, 3).every((v) => v < 60) && p.sublist(3).every((v) => v > 230);
    final sw1 = Stopwatch()..start();
    while (!listo(base) && sw1.elapsedMilliseconds < 8000) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await t.pump();
      base = await pantalla(mid - up, mid + up);
    }
    expect(listo(base), isTrue, reason: 'antes de resaltar se ve el PDF: negro y blanco en esos puntos ($base)');
    final g = await t.startGesture(a, kind: PointerDeviceKind.stylus);
    for (var i = 1; i <= 12; i++) {
      await g.moveTo(Offset.lerp(a, b, i / 12)!);
      await t.pump(const Duration(milliseconds: 8));
    }
    await t.pump();
    // con el trazo en curso (lápiz apoyado) ya se mezcla con el PDF
    amarilloSobreBlanco(await pantalla(mid - up, mid + up), 'con el trazo en curso');
    await g.up();
    await settle(t, 600);
    amarilloSobreBlanco(await pantalla(mid - up, mid + up), 'con el trazo terminado');

    // (1) quedó un trazo de resaltador
    final hls = [
      for (final s in ed.doc.strokes.values)
        if (s.k == 'hl') s,
    ];
    expect(hls, hasLength(1), reason: 'el resaltador deja un trazo hl');

    // (2) la tanda de resaltadores se pinta multiplicando
    final multiplied = find.byWidgetPredicate(
      (w) => w is CustomPaint && w.painter is InkPainter && (w.painter! as InkPainter).multiply,
    );
    expect(multiplied, findsAtLeastNWidgets(1), reason: 'la tanda de resaltadores se compone multiplicando');

    // (3) exportada la hoja: sobre el negro sigue oscuro y sobre el blanco es amarillento
    final s = Storage(root: root);
    await s.init();
    final sheet = ed.doc.sheetOfY(pdf.y);
    final px = await t.runAsync(() async {
      final images = await loadImages(s, ed.doc, sheet: sheet);
      final png = await renderSheetPng(ed.doc, sheet, images: images);
      for (final im in images.values) {
        im.dispose();
      }
      final img = await decodeImage(png);
      final data = (await img.toByteData())!.buffer.asUint8List();
      final k = img.width / kW;
      List<int> at(double y) {
        final cx = (x0 + x1) / 2;
        final i = (((y - sheet * kSheetStep) * k).round() * img.width + (cx * k).round()) * 4;
        return [data[i], data[i + 1], data[i + 2]];
      }

      final out = (at(edgeY - 5), at(edgeY + 5)); // el trazo mide 22: cubre 11 hacia cada lado
      img.dispose();
      return out;
    });
    final (onBlack, onWhite) = px!;
    expect(onBlack, everyElement(lessThan(60)), reason: 'el negro del PDF queda por encima del resaltador');
    expect(onWhite[0], greaterThan(170));
    expect(onWhite[1], greaterThan(170));
    expect(onWhite[2], lessThan(onWhite[0] - 40), reason: 'sobre el blanco se ve amarillo');
  });
}
