// Casos de integración: selection. Los registra app_test.dart (un solo arranque de la app para todos).

import 'dart:io';
import 'dart:math';

import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/data/media_import.dart';
import 'package:apuntes/features/editor/page_editor/page_editor.dart';
import 'package:apuntes/features/editor/panels/selection_menu.dart';
import 'package:apuntes/features/editor/tools/selection.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:material_ui/material_ui.dart';

import '../helpers.dart';
import '../tablet_sim.dart';

/// Registra los casos de selection.
void selectionTests() {
  testWidgets('seleccionar: hacia la derecha toma lo de adentro, hacia la izquierda todo lo que toca', (t) async {
    await start(t);
    await createNotebook(t, 'Selección');
    final p = docToScreen(t);
    // zona del recuadro (coordenadas del documento): A queda entero adentro, B cruza con casi todo afuera, C lejos
    const zone = Rect.fromLTRB(100, 100, 400, 300);
    await stylusLine(t, p(const Offset(150, 150)), p(const Offset(350, 250)));
    await stylusLine(t, p(const Offset(300, 200)), p(const Offset(900, 200)));
    await stylusLine(t, p(const Offset(600, 340)), p(const Offset(900, 340)));
    final ed = editor(t);
    expect(ed.doc.strokes.length, 3);
    final strokes = ed.doc.strokes.values.toList();
    final a = strokes.firstWhere((s) => zone.contains(s.bounds.center) && s.bounds.width < 300).id;
    final b = strokes.firstWhere((s) => s.bounds.width > 400 && s.bounds.center.dy < 300).id;
    final c = strokes.firstWhere((s) => s.bounds.center.dy > 300).id;

    await t.tap(find.byTooltip('Seleccionar'));
    await settle(t);

    // izquierda -> derecha: ventana
    var duringCapture = true, duringBand = false;
    await stylusDrag(
      t,
      p(zone.topLeft),
      p(zone.bottomRight),
      during: () {
        duringCapture = ed.sel.capture;
        duringBand = ed.sel.band != null;
      },
    );
    expect(duringBand, isTrue);
    expect(duringCapture, isFalse);
    expect(ed.sel.strokes, {a});
    expect(find.byType(SelectionMenu), findsOneWidget);

    // deseleccionar con la X de la barrita
    await t.tap(find.byTooltip('Deseleccionar'));
    await settle(t);
    expect(ed.sel.strokes, isEmpty);
    expect(find.byType(SelectionMenu), findsNothing);

    // derecha -> izquierda: captura
    duringCapture = false;
    await stylusDrag(t, p(zone.bottomRight), p(zone.topLeft), during: () => duringCapture = ed.sel.capture);
    expect(duringCapture, isTrue);
    expect(ed.sel.strokes, {a, b});
    expect(ed.sel.strokes, isNot(contains(c)));
    expect(find.byType(SelectionMenu), findsOneWidget);
  });

  testWidgets('selección: menú Orden lleva al frente y al fondo', (t) async {
    await start(t);
    await createNotebook(t, 'Orden');
    final p = docToScreen(t);
    // dos trazos que se cruzan: el horizontal se dibuja primero (abajo), el vertical después (arriba)
    await stylusLine(t, p(const Offset(200, 200)), p(const Offset(600, 200)));
    await stylusLine(t, p(const Offset(400, 100)), p(const Offset(400, 320)));
    final ed = editor(t);
    final low = ed.doc.strokes.values.firstWhere((s) => s.bounds.width > 300).id;
    expect(ed.doc.drawOrder().first.id, low);

    await t.tap(find.byTooltip('Seleccionar'));
    await settle(t);
    // ventana que encierra solo el horizontal
    await stylusDrag(t, p(const Offset(150, 170)), p(const Offset(650, 230)));
    expect(ed.sel.strokes, {low});
    expect(find.byType(SelectionMenu), findsOneWidget);

    await t.tap(find.byKey(const Key('selOrder')));
    await settle(t);
    await t.tap(find.text('Traer al frente'));
    await settle(t);
    expect(ed.doc.drawOrder().last.id, low);

    await t.tap(find.byKey(const Key('selOrder')));
    await settle(t);
    await t.tap(find.text('Enviar al fondo'));
    await settle(t);
    expect(ed.doc.drawOrder().first.id, low);

    // deshacer: vuelve al orden anterior (al frente)
    await t.tap(find.byTooltip('Deshacer'));
    await settle(t);
    expect(ed.doc.drawOrder().last.id, low);
  });

  testWidgets('selección: un toque elige la tinta, otro el resaltador (se mueve solo) y tocar afuera deselecciona', (
    t,
  ) async {
    await start(t);
    await createNotebook(t, 'Toque');
    final p = docToScreen(t);
    final ed = editor(t);
    // una "palabra" a lápiz y resaltada encima
    await stylusLine(t, p(const Offset(200, 200)), p(const Offset(400, 200)));
    await t.tap(find.byTooltip('Resaltador · tocá de nuevo para opciones'));
    await settle(t);
    await stylusLine(t, p(const Offset(200, 200)), p(const Offset(400, 200)));
    expect(ed.doc.strokes.length, 2);
    final hl = ed.doc.strokes.values.firstWhere((s) => s.k == 'hl');
    final ink = ed.doc.strokes.values.firstWhere((s) => s.k != 'hl');
    final hlBefore = hl.bounds, inkBefore = ink.bounds;

    await t.tap(find.byTooltip('Seleccionar'));
    await settle(t);

    Future<void> tapAt(Offset d) async {
      final g = await t.startGesture(p(d), kind: PointerDeviceKind.stylus);
      await g.up();
      await settle(t);
    }

    // el de más arriba que se ve es la tinta; tocar de nuevo en el mismo lugar alterna al resaltador
    await tapAt(const Offset(300, 200));
    expect(ed.sel.strokes, {ink.id});
    await tapAt(const Offset(300, 200));
    expect(ed.sel.strokes, {hl.id});

    // se mueve solo el resaltador
    await stylusDrag(t, p(const Offset(300, 200)), p(const Offset(300, 260)));
    expect(ed.doc.strokes[ink.id]!.bounds, inkBefore);
    expect(ed.doc.strokes[hl.id]!.bounds.top, greaterThan(hlBefore.top + 40));

    // tocar afuera: no queda nada seleccionado
    await tapAt(const Offset(500, 500));
    expect(ed.sel.isEmpty, isTrue);
    expect(find.byType(SelectionMenu), findsNothing);
  });

  testWidgets('selección: el resaltador sobre un texto de la hoja se elige con la banda y el texto queda elegido como tramo', (
    t,
  ) async {
    await start(t);
    await createNotebook(t, 'HlTexto');
    final ed = editor(t);
    final p = docToScreen(t);
    // un texto escrito con el teclado, como lo hace el usuario
    await t.tap(find.byTooltip('Texto con teclado'));
    await settle(t, 600);
    final tb = ed.doc.texts.values.single;
    await t.enterText(find.byKey(Key('para-${tb.id}-0')), 'hola mundo escrito');
    await settle(t, 300);
    final tbY = tb.y;
    final y = tb.y + ed.doc.lineAt(tb.y) * .5; // mitad del renglón
    // el resaltador encima del texto
    await t.tap(find.byTooltip('Resaltador · tocá de nuevo para opciones'));
    await settle(t, 600);
    await stylusLine(t, p(Offset(tb.x + 10, y)), p(Offset(tb.x + 220, y)));
    final hl = ed.doc.strokes.values.firstWhere(
      (s) => s.k == 'hl',
      orElse: () => throw StateError('el resaltador no dibujó sobre el texto'),
    );
    final hlBefore = hl.bounds;

    await t.tap(find.byTooltip('Seleccionar'));
    await settle(t);
    // recuadro de captura (derecha a izquierda) sobre todo
    await stylusDrag(t, p(Offset(tb.x + 400, y + 60)), p(Offset(tb.x - 20, tbY - 20)));
    expect(ed.sel.strokes, {hl.id});
    expect(ed.sel.texts, isEmpty, reason: 'el texto de una hoja es un flujo: la banda elige un tramo, no el bloque');
    expect(ed.texts.editor(tb.id)!.across, isNotNull, reason: 'el tramo de texto queda elegido');
    expect(find.text('Solo resaltador'), findsNothing, reason: 'ya no hay filtros: lo de adentro queda seleccionado');
    expect(find.text('Sin resaltador'), findsNothing);

    // se mueve el resaltador; el texto de la hoja se queda donde está
    await stylusDrag(t, p(Offset(tb.x + 100, y)), p(Offset(tb.x + 100, y + 80)));
    expect(ed.doc.texts[tb.id]!.y, tbY, reason: 'el texto de la hoja no se mueve');
    expect(ed.doc.strokes[hl.id]!.bounds.top, greaterThan(hlBefore.top + 40));
  });

  testWidgets('selección: escalar con la esquina, rotar con la manija, deshacer y tocar afuera cancela', (t) async {
    await start(t);
    await createNotebook(t, 'Manijas');
    final p = docToScreen(t);
    final ed = editor(t);
    // En la tablet real la parte visible de la hoja es mucho más baja que 800 unidades (escala ~1,6 en horizontal): todo
    // se acomoda dentro de lo que se ve (comprimiendo solo la altura) para no dibujar ni arrastrar fuera de la pantalla.
    final view = t.getRect(find.byType(PageEditor)), origin = p(Offset.zero);
    final visH = view.height / ed.scale;
    final top = (view.top - origin.dy) / ed.scale + visH * .22, ky = (visH * .5 / 600).clamp(0.2, 1.0);
    Offset q(double x, double y) => p(Offset(x, top + (y - 100) * ky));
    // dos trazos que se estiran juntos y uno lejos que no entra al recuadro
    await stylusLine(t, q(200, 200), q(400, 200));
    await stylusLine(t, q(200, 260), q(400, 320));
    await stylusLine(t, q(600, 700), q(800, 700));
    expect(ed.doc.strokes.length, 3);
    final ids = ed.doc.strokes.keys.toList();
    final far = ids.last;
    List<double> ptsOf(String id) => List<double>.of(ed.doc.strokes[id]!.pts);
    final before = {for (final id in ids) id: ptsOf(id)};
    final w0 = ed.doc.strokes[ids.first]!.w;

    await t.tap(find.byTooltip('Seleccionar'));
    await settle(t);
    await stylusDrag(t, q(150, 150), q(450, 360)); // ventana sobre los dos primeros
    expect(ed.sel.strokes, {ids[0], ids[1]});
    for (final n in ['tl', 'tr', 'br', 'bl', 'rotate']) {
      expect(find.byKey(Key('selHandle-$n')), findsOneWidget, reason: 'manija $n');
    }

    // escalar: la esquina de abajo-derecha se aleja el 50 % de la diagonal respecto de la de arriba-izquierda
    final tl = t.getCenter(find.byKey(const Key('selHandle-tl'))),
        br = t.getCenter(find.byKey(const Key('selHandle-br')));
    var live = 0.0;
    await stylusDrag(t, br, tl + (br - tl) * 1.5, during: () => live = ed.sel.drag!.xf.scale);
    expect(live, greaterThan(1.3));
    expect(ed.sel.isEmpty, isFalse, reason: 'después de escalar sigue seleccionado');
    final k = ed.doc.strokes[ids.first]!.w / w0;
    expect(k, closeTo(live, .01), reason: 'el grosor se multiplica por la escala');
    final sizeAfter = ed.doc.strokes[ids.first]!.bounds.width;
    expect(sizeAfter, greaterThan(200 * 1.3), reason: 'el trazo de 200 de largo quedó más grande');
    expect(ptsOf(far), before[far], reason: 'lo de afuera no se toca');

    // rotar ~90° con la manija de arriba (pantalla: del centro hacia arriba -> hacia la derecha)
    final rot = t.getCenter(find.byKey(const Key('selHandle-rotate')));
    final c =
        (t.getCenter(find.byKey(const Key('selHandle-tl'))) + t.getCenter(find.byKey(const Key('selHandle-br')))) / 2;
    final r = (rot - c).distance;
    final lenBefore = ed.doc.strokes[ids.first]!.bounds;
    await stylusDrag(
      t,
      rot,
      c + Offset(r, 0),
      during: () {
        expect(find.byKey(const Key('rotateAngleText')), findsOneWidget, reason: 'mientras se rota se ven los grados');
        expect((t.widget(find.byKey(const Key('rotateAngleText'))) as Text).data, endsWith('°'));
      },
    );
    expect(find.byKey(const Key('rotateAngleText')), findsNothing, reason: 'al soltar desaparece la etiqueta');
    final after = ed.doc.strokes[ids.first]!.bounds;
    expect(after.height, greaterThan(lenBefore.height), reason: 'giró: lo que era ancho ahora es más alto');
    expect(ed.doc.strokes[ids.first]!.w, closeTo(w0 * k, 1e-6), reason: 'rotar no cambia el grosor');

    // deshacer: rotar, escalar; cada uno es UN paso y vuelve todo exacto
    await t.tap(find.byTooltip('Deshacer'));
    await settle(t);
    expect(ed.doc.strokes[ids.first]!.bounds.width, closeTo(sizeAfter, 1e-6));
    await t.tap(find.byTooltip('Deshacer'));
    await settle(t);
    for (final id in ids) {
      expect(ptsOf(id), before[id], reason: 'deshacer vuelve los puntos exactos');
    }
    expect(ed.doc.strokes[ids.first]!.w, w0);

    // tocar afuera, sobre el trazo lejano: solo cancela (no elige nada); otro toque sí elige
    await t.tap(find.byTooltip('Rehacer'));
    await settle(t);
    await stylusDrag(t, q(100, 100), q(600, 450)); // vuelve a seleccionar los dos
    expect(ed.sel.strokes.length, 2);
    Future<void> tapAt(Offset d) async {
      final g = await t.startGesture(q(d.dx, d.dy), kind: PointerDeviceKind.stylus);
      await g.up();
      await settle(t);
    }

    await tapAt(const Offset(700, 700));
    expect(ed.sel.isEmpty, isTrue, reason: 'no quedó nada seleccionado');
    expect(find.byType(SelectionMenu), findsNothing);
    expect(find.byKey(const Key('selHandle-br')), findsNothing);
    await tapAt(const Offset(700, 700));
    expect(ed.sel.strokes, {far}, reason: 'el segundo toque, ya sin selección, elige');
  });

  testWidgets('#28: llevar una selección al borde de abajo desplaza el cuaderno', (t) async {
    await start(t);
    await createNotebook(t, 'BordeAuto');
    final ed = editor(t);
    for (var i = 0; i < 2; i++) {
      ed.doc.nb.sheets.add(ed.doc.nb.newSheet()); // varias hojas: hay hasta dónde bajar
    }
    final st = Stroke('st28', 'pen', '#22211e', 2.6, [150, 200, .5, 450, 200, .5]);
    ed.doc.strokes[st.id] = st;
    ed.doc.markDirtyElement(st);
    // ignore: invalid_use_of_protected_member
    ed.setState(() {});
    await settle(t, 800);

    await t.tap(find.byTooltip('Seleccionar'));
    await settle(t);
    final p = docToScreen(t), view = t.getRect(find.byType(PageEditor));
    final before = st.bounds, y0 = ed.scroll.offset;
    await stylusDrag(t, p(before.topLeft - const Offset(25, 25)), p(before.bottomRight + const Offset(25, 25)));
    expect(ed.sel.strokes, {st.id});

    // arrastrar el trazo hasta 20 px del borde de abajo y quedarse ahí ~1 s (tiempo real)
    final a = p(before.center), b = Offset(a.dx, view.bottom - 20);
    final g = await t.startGesture(a, kind: PointerDeviceKind.stylus);
    for (var i = 1; i <= 10; i++) {
      await g.moveTo(Offset.lerp(a, b, i / 10)!);
      await t.pump(const Duration(milliseconds: 16));
    }
    // quieto ~2,5 s, pero temblando como el lápiz de verdad: cada temblor no lo devuelve a la pantalla de arriba
    final end = DateTime.now().add(const Duration(milliseconds: 2500));
    var j = 0;
    while (DateTime.now().isBefore(end)) {
      await Future<void>.delayed(const Duration(milliseconds: 50));
      await g.moveBy(Offset((j++).isEven ? .5 : -.5, 0));
      await t.pump();
    }
    final y1 = ed.scroll.offset;
    await g.up();
    await settle(t, 600);
    expect(y1, greaterThan(y0 + 100), reason: 'el cuaderno bajó solo');
    final moved = ed.doc.strokes[st.id]!.bounds;
    expect(moved.top, greaterThan(kSheetStep), reason: 'pasó a la hoja siguiente');
    expect(moved.top * ed.scale - ed.scroll.offset, greaterThan(0), reason: 'el trazo quedó a la vista');
    expect(moved.top, greaterThan(before.top + (b.dy - a.dy) / ed.scale + 50), reason: 'viajó con la hoja');
    final yEnd = ed.scroll.offset;
    await settle(t, 300);
    expect(ed.scroll.offset, yEnd, reason: 'al soltar el scroll para');

    // deshacer: el trazo vuelve (no cambia los casos siguientes)
    await t.tap(find.byTooltip('Deshacer'));
    await settle(t);
    expect(ed.doc.strokes[st.id]!.bounds, before);
  });

  testWidgets('selección: las manijas del medio estiran solo a lo ancho o solo a lo alto (trazos e imagen)', (t) async {
    final img = await fakeImage(400, 300);
    Pickers.image = (_) async => img;
    await start(t);
    await createNotebook(t, 'Estirar');
    final p = docToScreen(t);
    final ed = editor(t);
    // igual que en el test de escalar: todo dentro de la parte visible de la hoja
    final view = t.getRect(find.byType(PageEditor)), origin = p(Offset.zero);
    final visH = view.height / ed.scale;
    final top = (view.top - origin.dy) / ed.scale + visH * .22, ky = (visH * .5 / 600).clamp(0.2, 1.0);
    Offset q(double x, double y) => p(Offset(x, top + (y - 100) * ky));
    // un trazo en L
    await stylusLine(t, q(200, 200), q(200, 450));
    await stylusLine(t, q(200, 450), q(450, 450));
    expect(ed.doc.strokes.length, 2);

    await t.tap(find.byTooltip('Seleccionar'));
    await settle(t);
    await stylusDrag(t, q(150, 150), q(500, 500)); // ventana sobre la L
    expect(ed.sel.strokes.length, 2);
    for (final n in ['top', 'right', 'bottom', 'left']) {
      expect(find.byKey(Key('selHandle-$n')), findsOneWidget, reason: 'manija $n');
    }
    final r0 = ed.sel.contentRect(ed.doc)!;

    // a la derecha: crece el ancho, el alto no
    final right = t.getCenter(find.byKey(const Key('selHandle-right')));
    await stylusDrag(t, right, right + const Offset(120, 0));
    final r1 = ed.sel.contentRect(ed.doc)!;
    expect(r1.width, greaterThanOrEqualTo(r0.width * 1.3), reason: 'se estiró a lo ancho');
    expect((r1.height - r0.height).abs(), lessThan(2), reason: 'el alto no cambia');

    // deshacer vuelve (y suelta la selección, como siempre): se mide la L directamente y se vuelve a seleccionar
    final lIds = Set.of(ed.sel.strokes);
    await t.tap(find.byTooltip('Deshacer'));
    await settle(t);
    final r2 = contentBounds([for (final id in lIds) ed.doc.strokes[id]!], const [], const [])!;
    expect(r2.width, closeTo(r0.width, 1e-6));
    expect(r2.height, closeTo(r0.height, 1e-6));
    await stylusDrag(t, q(150, 150), q(500, 500));
    expect(ed.sel.strokes, lIds);

    // hacia abajo: crece el alto, el ancho no
    final bottom = t.getCenter(find.byKey(const Key('selHandle-bottom')));
    await stylusDrag(t, bottom, bottom + const Offset(0, 40));
    final r3 = ed.sel.contentRect(ed.doc)!;
    expect(r3.height, greaterThan(r0.height * 1.05), reason: 'se estiró a lo alto');
    expect((r3.width - r0.width).abs(), lessThan(2), reason: 'el ancho no cambia');

    // una imagen sola: estirada a la derecha pierde la proporción
    await t.tap(find.byKey(const Key('insert')));
    await settle(t);
    await t.tap(find.text('Imagen'));
    await settle(t, 1200);
    final it = ed.doc.items.values.single;
    await t.tap(find.byTooltip('Seleccionar'));
    await settle(t);
    final g = await t.startGesture(p(it.rect.center), kind: PointerDeviceKind.stylus);
    await g.up();
    await settle(t);
    expect(ed.sel.items, {it.id});
    expect(ed.sel.strokes, isEmpty);
    final w0 = it.w, h0 = it.h;
    final side = t.getCenter(find.byKey(const Key('selHandle-right')));
    final target = Offset(min(side.dx + 60, view.right - 20), side.dy);
    await stylusDrag(t, side, target);
    final it2 = ed.doc.items[it.id]!;
    expect(it2.w, greaterThan(w0 * 1.02), reason: 'la imagen se ensanchó');
    expect(it2.h, closeTo(h0, 1e-6), reason: 'el alto queda igual: la proporción se rompe');
  });

  testWidgets('nota adhesiva: se pone con un toque del lápiz y se mueve desde su agarradera (#68, #69)', (t) async {
    await start(t);
    await createNotebook(t, 'Notas');
    final ed = editor(t);
    await t.tap(find.byKey(const Key('insert')));
    await settle(t);
    await t.tap(find.text('Nota adhesiva'));
    await settle(t, 600);
    expect(ed.doc.items, isEmpty, reason: 'todavía hay que tocar donde va');
    expect(ed.placing, isTrue);
    // un toque del lápiz la pone centrada ahí
    final p = docToScreen(t);
    const at = Offset(400, 450);
    final put = await t.startGesture(p(at), kind: PointerDeviceKind.stylus);
    await put.up();
    await settle(t, 600);
    final it = ed.doc.items.values.single;
    expect(it.type, 'sticky');
    expect(ed.placing, isFalse);
    expect((it.rect.center - at).distance, lessThan(2));
    expect(ed.doc.strokes, isEmpty);
    // el lápiz arrastra desde la agarradera de arriba y la nota se mueve (con la herramienta que haya)
    final x0 = it.x, y0 = it.y;
    final grip = t.getRect(find.byKey(ValueKey('sticky-grip-${it.id}')));
    await stylusDrag(t, grip.center, grip.center + const Offset(90, 60));
    expect(it.x - x0, closeTo(90 / ed.scale, 1.5));
    expect(it.y - y0, closeTo(60 / ed.scale, 1.5));
    expect(ed.doc.strokes, isEmpty, reason: 'no dibujó nada');
    expect(ed.sel.items, {it.id});
  });

  testWidgets('nota adhesiva: lo escrito encima se mueve y se borra con ella (#69)', (t) async {
    await start(t);
    await createNotebook(t, 'Notas');
    final ed = editor(t);
    await t.tap(find.byKey(const Key('insert')));
    await settle(t);
    await t.tap(find.text('Nota adhesiva'));
    await settle(t, 600);
    final p = docToScreen(t);
    final put = await t.startGesture(p(const Offset(400, 450)), kind: PointerDeviceKind.stylus);
    await put.up();
    await settle(t, 600);
    final it = ed.doc.items.values.single;
    // un trazo del lápiz adentro de la nota
    await stylusLine(t, p(it.rect.center + const Offset(-40, 0)), p(it.rect.center + const Offset(40, 20)));
    expect(ed.doc.strokes, hasLength(1));
    final s0 = ed.doc.strokes.values.single.bounds.left, x0 = it.x;
    // se arrastra la nota desde su agarradera: el trazo va con ella
    final grip = t.getRect(find.byKey(ValueKey('sticky-grip-${it.id}')));
    await stylusDrag(t, grip.center, grip.center + const Offset(100, 0));
    expect(it.x - x0, closeTo(100 / ed.scale, 1.5));
    expect(ed.doc.strokes.values.single.bounds.left - s0, closeTo(100 / ed.scale, 1.5));
    // se borra la nota elegida: el trazo también
    expect(ed.sel.strokes, hasLength(1));
    expect(ed.deleteSelected(), isTrue);
    await settle(t, 300);
    expect(ed.doc.items, isEmpty);
    expect(ed.doc.strokes, isEmpty);
  });

  testWidgets('nota adhesiva: el aviso tiene Cancelar para el táctil y se va al ponerla (#77)', (t) async {
    await start(t);
    await createNotebook(t, 'Notas');
    final ed = editor(t);
    Future<void> abrir() async {
      await t.tap(find.byKey(const Key('insert')));
      await settle(t);
      await t.tap(find.text('Nota adhesiva'));
      await settle(t, 600);
    }

    await abrir();
    expect(ed.placing, isTrue);
    await t.tap(find.widgetWithText(SnackBarAction, 'Cancelar'));
    await settle(t, 600);
    expect(ed.placing, isFalse);
    expect(ed.doc.items, isEmpty);
    expect(find.byType(SnackBar), findsNothing);
    // al ponerla con un toque, el aviso también se va
    await abrir();
    expect(ed.placing, isTrue);
    expect(find.byType(SnackBar), findsOneWidget);
    final put = await t.startGesture(docToScreen(t)(const Offset(400, 450)), kind: PointerDeviceKind.stylus);
    await put.up();
    await settle(t, 600);
    expect(ed.doc.items.values.single.type, 'sticky');
    expect(find.byType(SnackBar), findsNothing);
  });

  testWidgets('nota adhesiva: se le cambia el color desde la barrita y se deshace (#78)', (t) async {
    await start(t);
    await createNotebook(t, 'Notas');
    final ed = editor(t);
    await t.tap(find.byKey(const Key('insert')));
    await settle(t);
    await t.tap(find.text('Nota adhesiva'));
    await settle(t, 600);
    final put = await t.startGesture(docToScreen(t)(const Offset(400, 450)), kind: PointerDeviceKind.stylus);
    await put.up();
    await settle(t, 600);
    final id = ed.doc.items.values.single.id;
    // la agarradera la deja seleccionada (como en el caso de arriba)
    final grip = t.getRect(find.byKey(ValueKey('sticky-grip-$id')));
    await stylusDrag(t, grip.center, grip.center + const Offset(10, 10));
    expect(ed.sel.items, {id});
    await t.tap(find.byKey(const Key('selStickyColor')));
    await settle(t);
    await t.tap(find.byKey(const Key('stickyColor-#bae6fd')));
    await settle(t);
    expect(ed.doc.items[id]!.color, '#bae6fd');
    ed.undo();
    await settle(t);
    expect(ed.doc.items[id]!.color, '#fde68a');
  });

  testWidgets('con el dedo se selecciona y mueve una imagen / audio (issue #11a)', (t) async {
    final img = await fakeImage(400, 300);
    Pickers.image = (_) async => img;
    final audioSrc = File('${root.path}/clase.m4a')..writeAsBytesSync(List.filled(2048, 3));
    Pickers.audio = () async => audioSrc;
    Pickers.audioLength = (_) async => 4000;
    await start(t);
    await createNotebook(t, 'Dedo');
    for (final label in ['Imagen', 'Archivo de audio']) {
      await t.tap(find.byKey(const Key('insert')));
      await settle(t);
      await t.tap(find.text(label));
      await settle(t, 1200);
    }
    final ed = editor(t);
    final image = ed.doc.items.values.firstWhere((i) => i.type == 'image');
    final audio = ed.doc.items.values.firstWhere((i) => i.type == 'audio');
    // cada uno en su lugar (los dos se insertaron en el centro), uno al lado del otro: en la tablet en horizontal
    // se ven menos de 800 unidades de alto y un audio más abajo quedaba fuera de pantalla
    for (final (it, x, y) in [(image, 40.0, 150.0), (audio, 620.0, 250.0)]) {
      ed.doc.markDirtyElement(it);
      it
        ..x = x
        ..y = y;
      ed.doc.markDirtyElement(it);
    }
    ed.refresh();
    await t.tap(find.byTooltip('Lápiz · tocá de nuevo para opciones'));
    await settle(t);
    final p = docToScreen(t);
    Future<void> fingerTap(Offset a) async {
      final g = await t.startGesture(a, kind: PointerDeviceKind.touch);
      await t.pump(const Duration(milliseconds: 50));
      await g.up();
      await settle(t, 300);
    }

    // un toque del dedo elige (con el lápiz como herramienta) y aparecen la barrita y las manijas
    await fingerTap(p(Offset(image.x + image.w / 2, image.y + image.h / 2)));
    expect(ed.selI, {image.id});
    expect(find.byKey(const Key('selHandle-br')), findsOneWidget);
    await fingerTap(p(Offset(audio.x + 200, audio.y + 32)));
    expect(ed.selI, {audio.id}, reason: 'el audio también, tocando afuera del botón de reproducir');

    // arrastrar con el dedo lo elegido lo mueve, sin scrollear
    final y0 = ed.scroll.offset, x0 = audio.x, yy0 = audio.y;
    final from = p(Offset(audio.x + 200, audio.y + 32));
    final g = await t.startGesture(from, kind: PointerDeviceKind.touch);
    for (var i = 1; i <= 10; i++) {
      await g.moveTo(from + Offset(0, -12.0 * i));
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await settle(t, 300);
    expect(ed.scroll.offset, y0, reason: 'no scrolleó');
    expect(audio.y, lessThan(yy0 - 40), reason: 'el audio subió');
    expect(audio.x, closeTo(x0, 2));

    // arrastrar en otro lado sigue scrolleando
    final y1 = ed.scroll.offset;
    final other = t.getCenter(find.byType(PageEditor)) + const Offset(300, 0);
    final g2 = await t.startGesture(other, kind: PointerDeviceKind.touch);
    for (var i = 1; i <= 10; i++) {
      await g2.moveTo(other + Offset(0, -25.0 * i));
      await t.pump(const Duration(milliseconds: 16));
    }
    await g2.up();
    await settle(t, 300);
    expect(ed.scroll.offset, greaterThan(y1 + 50), reason: 'sigue scrolleando');
  });
}
