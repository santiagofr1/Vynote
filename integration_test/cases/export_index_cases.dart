// Casos de integración: export_index. Los registra app_test.dart (un solo arranque de la app para todos).

import 'dart:convert';
import 'dart:math';

import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/data/export.dart';
import 'package:apuntes/features/editor/page_editor/page_editor.dart';
import 'package:apuntes/features/editor/panels/selection_menu.dart';
import 'package:apuntes/features/editor/platform/handwriting.dart';
import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../helpers.dart';
import '../tablet_sim.dart';

/// Registra los casos de export_index.
void exportIndexTests() {
  testWidgets('Exportar: una sola opción con PDF, PNG y .vynote', (t) async {
    await start(t);
    await createNotebook(t, 'Exporta');
    for (var i = 0; i < 2; i++) {
      await t.tap(find.byKey(const Key('insert')));
      await settle(t);
      await t.tap(find.text('Hoja nueva'));
      await settle(t, 800);
    }
    // dentro del cuaderno: el menú ⋮ tiene una sola entrada "Exportar" (sin "Guardar como" ni el .vynote suelto)
    await t.tap(find.byKey(const Key('more')));
    await settle(t);
    expect(find.text('Exportar'), findsOneWidget);
    expect(find.text('Guardar como'), findsNothing);
    expect(find.text('Exportar cuaderno (.vynote)'), findsNothing);
    await t.tap(find.text('Exportar'));
    await settle(t, 600);
    for (final k in ['pdf', 'sheet', 'sheetpng', 'png', 'vynote']) {
      expect(find.byKey(Key('export-$k')), findsOneWidget, reason: 'opción $k');
    }
    // "Imágenes (PNG)" exporta todo el cuaderno: un .zip con un PNG por hoja (el diálogo del sistema se reemplaza)
    Uint8List? zipBytes;
    bool? wasZip;
    final savedImages = saveImages;
    saveImages = (bytes, name, zip) async {
      zipBytes = bytes;
      wasZip = zip;
      return true;
    };
    addTearDown(() => saveImages = savedImages);
    await t.tap(find.byKey(const Key('export-png')));
    for (var i = 0; i < 100 && zipBytes == null; i++) {
      await settle(t, 100);
    }
    expect(zipBytes, isNotNull);
    expect(wasZip, isTrue);
    final entries = ZipDecoder().decodeBytes(zipBytes!).where((f) => f.isFile).toList();
    expect(entries.map((f) => f.name), ['Exporta - hoja 01.png', 'Exporta - hoja 02.png', 'Exporta - hoja 03.png']);
    for (final f in entries) {
      expect(f.content.take(4).toList(), [0x89, 0x50, 0x4E, 0x47], reason: '${f.name} es un PNG');
    }
    await settle(t, 600);
    await t.tap(find.byKey(const Key('more')));
    await settle(t);
    await t.tap(find.text('Exportar'));
    await settle(t, 600);
    await t.tapAt(const Offset(10, 10)); // cierra la hoja sin guardar nada
    await settle(t, 600);
    expect(find.byKey(const Key('export-pdf')), findsNothing);

    // desde la biblioteca: mismas opciones menos "PDF de esta hoja"
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
    await t.longPress(find.byKey(const Key('nb-Exporta')));
    await settle(t, 600);
    expect(find.text('Exportar a PDF'), findsNothing);
    await t.tap(find.byKey(const Key('exportNotebook')));
    await settle(t, 600);
    for (final k in ['pdf', 'png', 'vynote']) {
      expect(find.byKey(Key('export-$k')), findsOneWidget, reason: 'opción $k');
    }
    expect(find.byKey(const Key('export-sheet')), findsNothing);
    expect(find.byKey(const Key('export-sheetpng')), findsNothing);
    await t.tapAt(const Offset(10, 10));
    await settle(t, 600);
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'índice: la herramienta Título marca tinta (letra reconocida) y texto, el panel numera por niveles y lleva a la hoja (issue #13)',
    (t) async {
      final saved = handwriting;
      handwriting = FakeHandwriting('Introducción');
      addTearDown(() => handwriting = saved);
      await start(t);
      await createNotebook(t, 'Indice');
      final ed = editor(t);
      // Todo se acomoda en lo que se ve (como en 'selección: escalar con la esquina...'); se recalcula en cada paso
      // porque el scroll y el ancho del editor (con los paneles abiertos) cambian.
      Offset Function(double, double) mk() {
        final p = docToScreen(t);
        final view = t.getRect(find.byType(PageEditor)), origin = p(Offset.zero);
        final visH = view.height / ed.scale;
        // bien adentro de la hoja que se ve (no en el borde de abajo de la anterior ni en el hueco entre hojas)
        final top = max((view.top - origin.dy) / ed.scale + visH * .22, ed.visibleSheet * kSheetStep + 60.0),
            ky = (visH * .5 / 600).clamp(0.2, 1.0);
        return (x, y) => p(Offset(x, top + (y - 100) * ky));
      }

      String fieldText() => t.widget<TextField>(find.byKey(const Key('headingName'))).controller!.text;
      List<String?> entry(String id) => [
        for (final w in t.widgetList<Text>(
          find.descendant(of: find.byKey(Key('indexEntry-$id')), matching: find.byType(Text)),
        ))
          w.data,
      ];

      // hoja 1: un trazo marcado con la letra reconocida
      var q = mk();
      await stylusLine(t, q(200, 200), q(400, 200));
      expect(ed.doc.strokes.length, 1);
      final id1 = ed.doc.strokes.keys.single;
      await t.tap(find.byTooltip('Título para el índice'));
      await settle(t);
      await stylusDrag(t, q(150, 150), q(450, 260));
      await settle(t, 600);
      expect(find.byKey(const Key('headingName')), findsOneWidget);
      expect(fieldText(), 'Introducción');
      await t.tap(find.byKey(const Key('headingOk')));
      await settle(t, 600);
      final h1 = ed.doc.sheets[0].heads.single;
      expect(h1.ids, [id1]);

      // hoja 2: otro trazo, con nombre escrito y un nivel más
      await t.tap(find.byKey(const Key('pagesBtn')));
      await settle(t, 600);
      await t.tap(find.byKey(const Key('addPage')));
      await settle(t, 800);
      await t.tap(find.byKey(const Key('pagesBtn'))); // cierra el panel
      await settle(t, 600);
      expect(ed.visibleSheet, 1);
      await t.tap(find.byTooltip('Lápiz · tocá de nuevo para opciones'));
      await settle(t);
      q = mk();
      await stylusLine(t, q(200, 200), q(400, 200));
      expect(ed.doc.strokes.length, 2);
      await t.tap(find.byTooltip('Título para el índice'));
      await settle(t);
      await stylusDrag(t, q(150, 150), q(450, 260));
      await settle(t, 600);
      await t.enterText(find.byKey(const Key('headingName')), 'Objetivos');
      await t.tap(find.byKey(const Key('headingLevelUp')));
      await t.pump();
      await t.tap(find.text('Agregar'));
      await settle(t, 600);
      final h2 = ed.doc.sheets[1].heads.single;

      // el panel: numerado por niveles, con la hoja a la derecha
      await t.tap(find.byKey(const Key('indexBtn')));
      await settle(t, 600);
      expect(entry(h1.id), ['1', 'Introducción', '1']);
      expect(entry(h2.id), ['1.1', 'Objetivos', '2']);

      // tocar una entrada lleva a su hoja
      expect(ed.visibleSheet, 1);
      await t.tap(find.byKey(Key('indexEntry-${h1.id}')));
      await settle(t, 1000);
      expect(ed.visibleSheet, 0);
      expect(t.widget<Text>(find.byKey(const Key('sheetCounter'))).data, '1 / 2');

      // borrar el primer trazo: su entrada desaparece (y Objetivos pasa a ser el 1)
      await t.tap(find.byTooltip('Seleccionar'));
      await settle(t);
      final p = docToScreen(t), r = ed.doc.strokes[id1]!.bounds;
      await stylusDrag(t, p(r.topLeft - const Offset(25, 25)), p(r.bottomRight + const Offset(25, 25)));
      expect(ed.sel.strokes, {id1});
      await t.tap(find.descendant(of: find.byType(SelectionMenu), matching: find.text('Eliminar')));
      await settle(t, 600);
      expect(ed.doc.strokes.length, 1);
      expect(find.byKey(Key('indexEntry-${h1.id}')), findsNothing);
      expect(entry(h2.id), ['1', 'Objetivos', '2']);

      await t.tap(find.byKey(const Key('back')));
      await settle(t, 1200);
    },
  );

  testWidgets('índice: Título sobre trazos elegidos con Seleccionar reconoce lo escrito sin cambiar de herramienta', (t) async {
    final saved = handwriting;
    handwriting = FakeHandwriting('Capítulo uno');
    addTearDown(() => handwriting = saved);
    await start(t);
    await createNotebook(t, 'TituloTrazos');
    final ed = editor(t);
    final p = docToScreen(t);
    await stylusLine(t, p(const Offset(200, 300)), p(const Offset(400, 300)));
    final id = ed.doc.strokes.keys.single;
    await t.tap(find.byTooltip('Seleccionar'));
    await settle(t);
    final r = ed.doc.strokes[id]!.bounds;
    await stylusDrag(t, p(r.topLeft - const Offset(25, 25)), p(r.bottomRight + const Offset(25, 25)));
    expect(ed.sel.strokes, {id});

    await t.tap(find.byTooltip('Título para el índice'));
    await settle(t, 600);
    expect(find.byKey(const Key('headingName')), findsOneWidget);
    expect(t.widget<TextField>(find.byKey(const Key('headingName'))).controller!.text, 'Capítulo uno');
    expect(ed.tools.tool, Tool.select, reason: 'sigue con Seleccionar');
    await t.tap(find.byKey(const Key('headingOk')));
    await settle(t, 600);
    expect(ed.doc.sheets[0].heads.single.ids, [id]);
    expect(ed.sel.strokes, {id}, reason: 'la selección sigue');
    expect(ed.tools.tool, Tool.select);
  });

  testWidgets('índice: exportar el mapa conceptual como imagen y como archivo .mm (issue #17)', (t) async {
    await start(t);
    await createNotebook(t, 'Mapa & Co');
    final ed = editor(t);
    await t.tap(find.byKey(const Key('indexBtn')));
    await settle(t, 600);
    expect(find.byKey(const Key('indexMindMap')), findsNothing, reason: 'sin títulos no hay mapa que exportar');
    await t.tap(find.byKey(const Key('indexBtn'))); // cierra el panel
    await settle(t, 600);
    // dos títulos marcados (uno de segundo nivel)
    ed.doc.sheets[0].heads
      ..add(Heading('h-uno', title: 'Introducción', ids: ['x1']))
      ..add(Heading('h-dos', level: 2, title: 'Objetivos <básicos>', y: 100, ids: ['x2']));
    await t.tap(find.byKey(const Key('indexBtn')));
    await settle(t, 600);
    expect(find.byKey(const Key('indexMindMap')), findsOneWidget);

    final savedMap = saveMindMap;
    addTearDown(() => saveMindMap = savedMap);
    final files = <String, Uint8List>{};
    saveMindMap = (bytes, name, mime) async {
      files[name] = bytes;
      return true;
    };

    // un toque abre la vista previa (con el mapa ya dibujado) y de ahí se guarda la imagen
    await t.tap(find.byKey(const Key('indexMindMap')));
    await settle(t, 3000);
    expect(find.byKey(const Key('mindMapPreview')), findsOneWidget);
    expect(find.text('Mapa del índice'), findsOneWidget);
    await t.tap(find.byKey(const Key('mindMapSavePng')));
    await settle(t, 1500);
    expect(find.byKey(const Key('mindMapPreview')), findsNothing);
    final png = files['Mapa & Co - mapa.png']!;
    expect(png.sublist(0, 8), [137, 80, 78, 71, 13, 10, 26, 10], reason: 'un PNG válido');
    final dim = ByteData.sublistView(png);
    expect(dim.getUint32(16), greaterThan(200));
    expect(dim.getUint32(20), greaterThan(100));

    // cancelar no guarda nada
    await t.tap(find.byKey(const Key('indexMindMap')));
    await settle(t, 3000);
    await t.tap(find.byKey(const Key('mindMapCancel')));
    await settle(t, 600);
    expect(files.length, 1);

    // y el mapa editable (.mm) con los títulos
    await t.tap(find.byKey(const Key('indexMindMap')));
    await settle(t, 3000);
    await t.tap(find.byKey(const Key('mindMapSaveMm')));
    await settle(t, 800);
    final mm = utf8.decode(files['Mapa & Co - mapa.mm']!);
    expect(mm, contains('<map version="1.0.1">'));
    expect(mm, contains('TEXT="Mapa &amp; Co"'));
    expect(mm, contains('TEXT="Introducción"'));
    expect(mm, contains('TEXT="Objetivos &lt;básicos&gt;"'));
    expect(files.length, 2);

    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
  });

  testWidgets('exportar sin el fondo de la hoja: PNG sobre blanco; con fondo, papel y cuadrícula (issue #39)', (
    t,
  ) async {
    await start(t);
    await createNotebook(t, 'SinFondo');
    final d = editor(t).doc;
    d.sheets[0]
      ..bg = 'grid'
      ..paper = '#fbf3e0';
    d.strokes['trazo'] = Stroke('trazo', 'pen', '#22211e', 3, [300, 400, .5, 500, 450, .5, 700, 400, .5]);
    await settle(t, 800);
    final savedImages = saveImages;
    addTearDown(() => saveImages = savedImages);
    final ts = editor(t).ts;
    final antes = ts.exportBackground;

    Future<img.Image> exportar(bool fondo) async {
      await t.tap(find.byKey(const Key('more')));
      await settle(t);
      await t.tap(find.text('Exportar'));
      await settle(t, 600);
      final sw = t.widget<SwitchListTile>(find.byKey(const Key('exportBg')));
      if (sw.value != fondo) {
        await t.tap(find.byKey(const Key('exportBg')));
        await settle(t);
      }
      Uint8List? out;
      saveImages = (bytes, name, zip) async {
        out = bytes;
        return true;
      };
      await t.tap(find.byKey(const Key('export-png')));
      for (var i = 0; i < 100 && out == null; i++) {
        await settle(t, 100);
      }
      expect(out, isNotNull);
      return img.decodePng(out!)!;
    }

    bool blanco(img.Pixel p) => p.r == 255 && p.g == 255 && p.b == 255;
    final sin = await exportar(false);
    expect(blanco(sin.getPixel(8, 8)), isTrue, reason: 'sin fondo: blanco lejos del trazo');
    expect(ts.exportBackground, isFalse, reason: 'la elección quedó recordada');
    final con = await exportar(true);
    expect(blanco(con.getPixel(8, 8)), isFalse, reason: 'con fondo: papel crema');
    // restaurar la preferencia
    if (ts.exportBackground != antes) {
      await t.tap(find.byKey(const Key('more')));
      await settle(t);
      await t.tap(find.text('Exportar'));
      await settle(t, 600);
      await t.tap(find.byKey(const Key('exportBg')));
      await settle(t);
      await t.tapAt(const Offset(10, 10));
      await settle(t, 600);
    }
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
  });
}
