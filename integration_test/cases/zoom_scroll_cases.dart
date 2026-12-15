// Casos de integración: zoom_scroll. Los registra app_test.dart (un solo arranque de la app para todos).

import 'dart:math';

import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/data/storage.dart';
import 'package:apuntes/features/editor/page_editor/page_editor.dart';
import 'package:apuntes/rendering/sheet_image_cache.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:material_ui/material_ui.dart';

import '../helpers.dart';
import '../tablet_sim.dart';

/// Registra los casos de zoom_scroll.
void zoomScrollTests() {
  testWidgets('zoom con dos dedos y candado', (t) async {
    await start(t);
    await createNotebook(t, 'Zoom');
    final ed = editor(t);
    ed.widget.tools.zoom = 1;
    ed.widget.tools.zoomLocked = false;
    final c = sheetCenter(t);

    Future<void> pinch(double from, double to) async {
      final a = await t.createGesture(kind: PointerDeviceKind.touch);
      final b = await t.createGesture(kind: PointerDeviceKind.touch);
      await a.down(c - Offset(from, 0));
      await t.pump(const Duration(milliseconds: 30));
      await b.down(c + Offset(from, 0));
      for (var i = 1; i <= 10; i++) {
        final d = from + (to - from) * i / 10;
        await a.moveTo(c - Offset(d, 0));
        await b.moveTo(c + Offset(d, 0));
        await t.pump(const Duration(milliseconds: 16));
      }
      await a.up();
      await b.up();
      await settle(t, 300);
    }

    await pinch(100, 200);
    expect(ed.widget.tools.zoom, closeTo(2, .15), reason: 'separar los dedos agranda');

    // candado: pellizcar ya no cambia el zoom
    await t.tap(find.byTooltip('Fijar el zoom'));
    await settle(t);
    final fixed = ed.widget.tools.zoom;
    await pinch(200, 100);
    expect(ed.widget.tools.zoom, fixed);
    expect(find.byKey(const Key('nbTitle')), findsOneWidget, reason: 'mantener dos dedos no abre el menú de pegar');
    expect(find.text('Pegar acá'), findsNothing);
  });

  testWidgets('candado del zoom: un dedo no mueve la hoja y dos dedos sí', (t) async {
    await start(t);
    await createNotebook(t, 'Candado');
    final ed = editor(t);
    ed.widget.tools.zoomLocked = false;
    final c = sheetCenter(t);

    Future<void> drag(int fingers) async {
      final gs = [for (var i = 0; i < fingers; i++) await t.createGesture(kind: PointerDeviceKind.touch)];
      for (var i = 0; i < gs.length; i++) {
        await gs[i].down(c + Offset(i * 100.0, 200));
        await t.pump(const Duration(milliseconds: 30));
      }
      for (var s = 1; s <= 10; s++) {
        for (var i = 0; i < gs.length; i++) {
          await gs[i].moveTo(c + Offset(i * 100.0, 200 - s * 25.0));
        }
        await t.pump(const Duration(milliseconds: 16));
      }
      for (final g in gs) {
        await g.up();
      }
      await settle(t, 300);
    }

    await t.tap(find.byTooltip('Fijar el zoom'));
    await settle(t);
    expect(ed.widget.tools.zoomLocked, isTrue);
    final y0 = ed.scroll.offset;
    await drag(1);
    expect(ed.scroll.offset, y0, reason: 'un dedo no mueve la hoja con el candado');
    await drag(2);
    expect(ed.scroll.offset, greaterThan(y0 + 50), reason: 'dos dedos sí');
    await t.tap(find.byWidgetPredicate((w) => w is Tooltip && (w.message ?? '').startsWith('Zoom fijo')));
    await settle(t);
    expect(ed.widget.tools.zoomLocked, isFalse);
  });

  testWidgets('candado del zoom: al final, tirar con dos dedos y mantener agrega una hoja', (t) async {
    await start(t);
    await createNotebook(t, 'CandadoHoja');
    final ed = editor(t);
    ed.widget.tools.zoomLocked = false;
    await t.tap(find.byTooltip('Fijar el zoom'));
    await settle(t);
    expect(ed.widget.tools.zoomLocked, isTrue);
    ed.scroll.jumpTo(ed.scroll.position.maxScrollExtent); // al final de la última hoja
    await settle(t);
    final n0 = ed.doc.sheetCount, c = sheetCenter(t);

    final a = await t.createGesture(kind: PointerDeviceKind.touch);
    final b = await t.createGesture(kind: PointerDeviceKind.touch);
    await a.down(c + const Offset(-60, 200));
    await t.pump(const Duration(milliseconds: 30));
    await b.down(c + const Offset(60, 200));
    await t.pump(const Duration(milliseconds: 30));
    for (var s = 1; s <= 12; s++) {
      await a.moveTo(c + Offset(-60, 200 - s * 25.0));
      await b.moveTo(c + Offset(60, 200 - s * 25.0));
      await t.pump(const Duration(milliseconds: 16));
    }
    // mantener ~1,2 s (tiempo real) hasta que se llene el círculo
    final end = DateTime.now().add(const Duration(milliseconds: 1200));
    while (DateTime.now().isBefore(end)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await t.pump();
    }
    await a.up();
    await b.up();
    await settle(t, 1200);
    expect(ed.doc.sheetCount, n0 + 1, reason: 'se agregó una hoja');

    await t.tap(find.byWidgetPredicate((w) => w is Tooltip && (w.message ?? '').startsWith('Zoom fijo')));
    await settle(t);
    expect(ed.widget.tools.zoomLocked, isFalse);
  });

  testWidgets('zoom en la PC: Ctrl + rueda agranda alrededor del cursor y la rueda sola scrollea', (t) async {
    await start(t);
    await createNotebook(t, 'Rueda');
    final ed = editor(t);
    ed.widget.tools.zoom = 1;
    ed.widget.tools.zoomLocked = false;
    final c = sheetCenter(t);
    final vp = find
        .descendant(of: find.byType(PageEditor), matching: find.byType(Listener))
        .evaluate()
        .map((e) => e.renderObject as RenderBox)
        .firstWhere((b) => b.hasSize && (b.size.height - ed.scroll.position.viewportDimension).abs() < .5);
    Offset off() => Offset(ed.hscroll.hasClients ? ed.hscroll.offset : 0, ed.scroll.offset);

    Future<void> wheel(double dy, Offset at) async {
      await t.sendEventToBinding(
        PointerScrollEvent(kind: PointerDeviceKind.mouse, position: at, scrollDelta: Offset(0, dy)),
      );
      await settle(t, 300);
    }

    // rueda sola: scrollea y no cambia el zoom
    final z0 = ed.ts.zoom, y0 = ed.scroll.offset;
    await wheel(120, c);
    expect(ed.ts.zoom, z0, reason: 'la rueda sola no cambia el zoom');
    expect(ed.scroll.offset, greaterThan(y0 + 20), reason: 'la rueda sola scrollea');

    // Ctrl + rueda hacia arriba: agranda y deja quieto el punto bajo el cursor
    // en el centro horizontal: en la tablet acostada la hoja es más angosta que la pantalla y va centrada, así que al
    // agrandar crece alrededor de su centro y un punto corrido a un costado se mueve (no hay scroll lateral que lo sostenga)
    final p = c + const Offset(0, 60);
    final f = p - vp.localToGlobal(Offset.zero);
    final y1 = ed.scroll.offset, z1 = ed.ts.zoom;
    final before = ed.layout.toPage(f, off());
    await simulateKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await wheel(-120, p);
    expect(ed.ts.zoom, closeTo(z1 * exp(.24), .01), reason: 'Ctrl + rueda hacia arriba agranda');
    final after = ed.layout.toPage(f, off());
    expect((after - before).distance * ed.ts.zoom, lessThan(2), reason: 'el punto bajo el cursor no se mueve');
    expect(ed.scroll.offset, isNot(y1), reason: 'el scroll solo cambió para sostener el punto');

    // con el candado puesto, Ctrl + rueda no cambia el zoom
    await simulateKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await t.tap(find.byTooltip('Fijar el zoom'));
    await settle(t);
    expect(ed.ts.zoomLocked, isTrue);
    final fixed = ed.ts.zoom, yFixed = ed.scroll.offset;
    await simulateKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await wheel(-120, p);
    await simulateKeyUpEvent(LogicalKeyboardKey.controlLeft);
    expect(ed.ts.zoom, fixed, reason: 'con el candado no hay zoom');
    expect(ed.scroll.offset, yFixed, reason: 'ni scroll con Ctrl');
    expect(t.takeException(), isNull);
  });

  testWidgets('pellizco después de poner y sacar el candado: el zoom crece parejo y la hoja no tiembla (#27)', (
    t,
  ) async {
    await start(t);
    await createNotebook(t, 'Pellizco');
    final ed = editor(t);
    ed.widget.tools.zoom = 1;
    ed.widget.tools.zoomLocked = false;
    await t.tap(find.byTooltip('Fijar el zoom'));
    await settle(t);
    await t.tap(find.byWidgetPredicate((w) => w is Tooltip && (w.message ?? '').startsWith('Zoom fijo')));
    await settle(t);
    expect(ed.widget.tools.zoomLocked, isFalse);

    final c = sheetCenter(t);
    final vp = find
        .descendant(of: find.byType(PageEditor), matching: find.byType(Listener))
        .evaluate()
        .map((e) => e.renderObject as RenderBox)
        .firstWhere((b) => b.hasSize && (b.size.height - ed.scroll.position.viewportDimension).abs() < .5);
    final f = c - vp.localToGlobal(Offset.zero);
    Offset off() => Offset(ed.hscroll.hasClients ? ed.hscroll.offset : 0, ed.scroll.offset);
    final p0 = ed.layout.toPage(f, off());
    final a = await t.createGesture(kind: PointerDeviceKind.touch);
    final b = await t.createGesture(kind: PointerDeviceKind.touch);
    await a.down(c - const Offset(100, 0));
    await b.down(c + const Offset(100, 0));
    await t.pump(const Duration(milliseconds: 16));
    var last = ed.widget.tools.zoom;
    for (var i = 1; i <= 20; i++) {
      // se mide al terminar de pintar el cuadro, antes de cualquier corrección posterior
      double? err;
      WidgetsBinding.instance.addPostFrameCallback((_) => err = (ed.layout.scrollFor(p0, f) - off()).distance);
      await a.moveTo(c - Offset(100 + 10.0 * i, 0));
      await b.moveTo(c + Offset(100 + 10.0 * i, 0));
      await t.pump(const Duration(milliseconds: 16));
      expect(ed.widget.tools.zoom, greaterThanOrEqualTo(last - 1e-9), reason: 'zoom monótono (cuadro $i)');
      last = ed.widget.tools.zoom;
      expect(err, isNotNull);
      expect(err!, lessThan(3), reason: 'la hoja no se corre del foco (cuadro $i)');
    }
    await a.up();
    await b.up();
    await settle(t, 300);
    expect(ed.widget.tools.zoom, greaterThan(2));
  });

  testWidgets('scroll rápido de punta a punta: sin errores; quieto usa imágenes; un trazo nuevo se ve y se guarda', (
    t,
  ) async {
    // cuaderno de 6 hojas con bastante tinta por hoja (más de SheetImageCache.defaultMinPoints: vale una imagen)
    final perStroke = SheetImageCache.defaultMinPoints ~/ 40 + 20;
    final s = Storage(root: root);
    await s.init();
    final nb = Notebook.create('Veloz');
    for (var i = 0; i < 5; i++) {
      nb.sheets.add(nb.newSheet());
    }
    final doc = NotebookDoc(nb);
    for (var k = 0; k < nb.sheets.length; k++) {
      for (var j = 0; j < 40; j++) {
        final y = k * kSheetStep + 80 + j * 32.0;
        doc.strokes['s$k-$j'] = Stroke('s$k-$j', 'pen', '#000000', 3, [
          for (var i = 0; i < perStroke; i++) ...[100 + i * 800 / perStroke, y + (i.isEven ? 0 : 6), .6],
        ]);
      }
    }
    final total = doc.strokes.length;
    await s.saveIndex(NotesIndex(last: nb.id, notebooks: [nb]));
    await s.saveNotebook(doc);

    await start(t);
    await t.tap(find.byKey(const Key('nb-Veloz')));
    await settle(t, 1500);
    final ed = editor(t);
    expect(ed.doc.sheetCount, 6);

    // de punta a punta con el dedo, rápido: hacia el final y de vuelta
    final max = ed.scroll.position.maxScrollExtent;
    for (var i = 0; i < 25 && ed.scroll.offset < max - 50; i++) {
      await t.fling(find.byType(PageEditor), const Offset(0, -600), 6000);
      await settle(t, 250);
    }
    expect(ed.scroll.offset, greaterThan(max * .8), reason: 'llegó (casi) al final');
    for (var i = 0; i < 25 && ed.scroll.offset > 50; i++) {
      await t.fling(find.byType(PageEditor), const Offset(0, 600), 6000);
      await settle(t, 250);
    }
    expect(t.takeException(), isNull);

    // quieto: la hoja que se ve termina dibujándose con imagen (se espera de verdad: el rasterizado es asíncrono)
    String visibleId() => ed.doc.sheets[ed.visibleSheet].id;
    for (var i = 0; i < 60 && !ed.sheetUsesImage(visibleId()); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(ed.sheetUsesImage(visibleId()), isTrue, reason: 'quieta, la hoja visible usa imagen');
    expect(t.takeException(), isNull);

    // quieto: en <= 1,5 s TODAS las hojas visibles quedan con modo image (todas sus franjas listas, sin vectorial)
    bool visiblesListas() {
      for (var k = 0; k < ed.doc.sheetCount; k++) {
        if (!ed.imageCache.visibleSheets.contains(ed.doc.sheets[k].id)) continue;
        for (final e in ed.imageCache.entriesOf(ed.doc.sheets[k].id)) {
          if (e.cacheable && e.mode != InkPaintMode.image) return false;
        }
      }
      return true;
    }

    final t0 = DateTime.now();
    while (!visiblesListas() && DateTime.now().difference(t0) < const Duration(milliseconds: 1500)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await t.pump(const Duration(milliseconds: 30));
    }
    expect(
      visiblesListas(),
      isTrue,
      reason: 'quieto, en 1,5 s las hojas visibles quedan con todas las franjas (modo image)',
    );

    // escribir un trazo en una hoja después del scroll: se ve (vectorial al instante) y se guarda
    ed.scrollToSheet(2, animate: false);
    await settle(t, 800);
    final id = ed.doc.sheets[2].id;
    final ver = ed.inkVersionOf(id).value;
    final p = docToScreen(t);
    await stylusLine(t, p(const Offset(300, 2 * kSheetStep + 250)), p(const Offset(700, 2 * kSheetStep + 250)));
    expect(ed.doc.strokes.length, total + 1);
    expect(ed.inkVersionOf(id).value, greaterThan(ver), reason: 'la hoja se repintó con el trazo nuevo');
    expect(ed.sheetUsesImage(id), isFalse, reason: 'recién escrito: vectorial, no una imagen vieja sin el trazo');
    for (var i = 0; i < 60 && !ed.sheetUsesImage(id); i++) {
      await Future<void>.delayed(const Duration(milliseconds: 100));
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(ed.sheetUsesImage(id), isTrue, reason: 'al quedar quieta se regenera con el trazo');

    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1500);
    final saved = await savedNotebook('Veloz');
    final s2 = Storage(root: root);
    await s2.init();
    expect((await s2.loadNotebook(saved)).strokes.length, total + 1, reason: 'el trazo nuevo quedó en disco');
  });

  testWidgets('hojas con lápiz y bolígrafo: abrir, desplazar, descargar y volver; las hojas se ven con malla', (
    t,
  ) async {
    // 12 hojas, cada una con trazos de lápiz y de bolígrafo (las mallas se arman al cargar y se sueltan al descargar)
    final s = Storage(root: root);
    await s.init();
    final nb = Notebook.create('Mallas');
    while (nb.sheets.length < 12) {
      nb.sheets.add(nb.newSheet());
    }
    final doc = NotebookDoc(nb);
    for (var k = 0; k < nb.sheets.length; k++) {
      for (var j = 0; j < 20; j++) {
        final y = k * kSheetStep + 80 + j * 40.0;
        final kind = j.isEven ? 'pencil' : 'pen';
        doc.strokes['m$k-$j'] = Stroke('m$k-$j', kind, '#22211e', 3, [
          for (var i = 0; i < 120; i++) ...[100 + i * 6.0, y + (i % 5) * 3, .3 + (i % 7) * .08],
        ]);
      }
    }
    await s.saveIndex(NotesIndex(last: nb.id, notebooks: [nb]));
    await s.saveNotebook(doc);

    await start(t);
    await t.tap(find.byKey(const Key('nb-Mallas')));
    await settle(t, 1500);
    final ed = editor(t);
    expect(ed.doc.sheetCount, 12);

    bool conMalla(int k) {
      final id = ed.doc.sheets[k].id;
      if (!ed.doc.isLoaded(id)) return false;
      final mine = [
        for (final st in ed.doc.strokes.values)
          if (ed.doc.sheetOfElement(st) == k) st,
      ];
      return mine.length == 20 && mine.every((st) => st.mesh != null);
    }

    await settle(t, 800);
    expect(conMalla(ed.visibleSheet), isTrue, reason: 'la hoja inicial llega con malla');

    // hasta el final y de vuelta, rápido
    final max = ed.scroll.position.maxScrollExtent;
    for (var i = 0; i < 25 && ed.scroll.offset < max - 50; i++) {
      await t.fling(find.byType(PageEditor), const Offset(0, -600), 6000);
      await settle(t, 250);
    }
    for (var i = 0; i < 25 && ed.scroll.offset > 50; i++) {
      await t.fling(find.byType(PageEditor), const Offset(0, 600), 6000);
      await settle(t, 250);
    }
    expect(t.takeException(), isNull);

    // descargar una hoja lejana a mano (suelta mallas y lotes) y volver a ella: se recarga y se ve con malla
    final far = ed.doc.sheetCount - 1;
    final farId = ed.doc.sheets[far].id;
    final farStrokes = [
      for (final st in ed.doc.strokes.values)
        if (ed.doc.sheetOfElement(st) == far) st,
    ];
    final r = await t.runAsync(() => ed.widget.store.unloadSheets(ed.doc, [farId]));
    if (r != null && r.unloaded.contains(farId)) {
      for (final st in farStrokes) {
        expect(st.mesh, isNull, reason: 'la hoja descargada soltó la malla');
        expect(st.batchCache, isNull, reason: 'y el lote');
      }
      expect(ed.doc.isLoaded(farId), isFalse);
    }
    ed.scrollToSheet(far, animate: false);
    for (var i = 0; i < 40 && !conMalla(far); i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 50));
    }
    expect(t.takeException(), isNull);
    expect(ed.doc.isLoaded(farId), isTrue, reason: 'volvió a cargarse');
    // las mallas del trazo recién cargado llegan del isolate o se arman al primer dibujo
    await settle(t, 600);
    expect(conMalla(far), isTrue, reason: 'tras recargar, la hoja vuelve con malla');
    expect(t.takeException(), isNull);
  });

  testWidgets(
    'scroll rápido: el pulgar del costado aparece al scrollear, lleva a la última hoja arrastrándolo y se esconde solo',
    (t) async {
      await start(t);
      await createNotebook(t, 'Scroll rápido');
      final ed = editor(t);
      while (ed.doc.sheetCount < 12) {
        ed.doc.addSheet();
      }
      // ignore: invalid_use_of_protected_member
      ed.setState(() {});
      await settle(t, 600);
      final thumb = find.byKey(const Key('fastScrollThumb'));
      bool tocable() =>
          !t.widget<IgnorePointer>(find.ancestor(of: thumb, matching: find.byType(IgnorePointer)).first).ignoring;

      // un fling con el dedo: el pulgar aparece
      await t.fling(find.byType(PageEditor), const Offset(0, -400), 1500);
      await settle(t, 200);
      expect(thumb, findsOneWidget);
      expect(tocable(), isTrue);

      // se arrastra hasta abajo: la burbuja dice en qué hoja va
      final g = await t.startGesture(t.getCenter(thumb));
      var vistaBurbuja = false;
      // de sobra para cualquier alto de pantalla: el pulgar se frena al final del recorrido
      for (var i = 0; i < 25; i++) {
        await g.moveBy(const Offset(0, 80));
        await t.pump(const Duration(milliseconds: 50));
        if (find.textContaining('de 12').evaluate().isNotEmpty) vistaBurbuja = true;
      }
      expect(vistaBurbuja, isTrue);
      await g.up();
      await settle(t, 300);
      expect(ed.mostVisibleSheet, anyOf(11, 10));

      // sin tocar nada, se esconde solo
      await settle(t, 2000);
      expect(tocable(), isFalse);
    },
  );
}
