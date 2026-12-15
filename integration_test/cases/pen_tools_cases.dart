// Casos de integración: pen_tools. Los registra app_test.dart (un solo arranque de la app para todos).

import 'dart:math';

import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/features/editor/page_editor/page_editor.dart';
import 'package:apuntes/shared/tool_labels.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:material_ui/material_ui.dart';

import '../helpers.dart';
import '../tablet_sim.dart';

/// Registra los casos de pen_tools.
void penToolsTests() {
  testWidgets(
    'barra: tocar un favorito lo elige (sin reordenar) y el color que se cambie edita ese favorito (issue #23)',
    (t) async {
      await start(t);
      await createNotebook(t, 'Favoritos');
      final ts = editor(t).ts;
      final antes = List<String>.from(ts.favorites);
      await t.tap(find.byKey(const ValueKey('fav-2')));
      await settle(t);
      expect(ts.pen.color, antes[2]);
      expect(ts.favSel, 2);
      expect(ts.favorites, antes, reason: 'elegir un favorito no los reordena');
      const nuevo = '#7b3a43';
      ts.setColor(nuevo); // lo que hacen la rueda, el hex y el cuentagotas
      editor(t).widget.onPrefsChanged();
      await t.tap(find.byKey(const ValueKey('fav-0')));
      await settle(t);
      expect(ts.pen.color, antes[0]);
      expect(ts.favorites, [antes[0], antes[1], nuevo, antes[3]]);
      await t.longPress(find.byKey(const ValueKey('fav-0')));
      await settle(t);
      expect(find.byKey(const Key('eyedropper')), findsNothing, reason: 'mantener apretado en la barra no hace nada');
      expect(ts.favorites.length, 4);
      await t.tap(find.byKey(const Key('back')));
      await settle(t, 1200);
    },
  );

  testWidgets(
    'decorador: su botón abre el panel, elige forma, tipo de trazo y fondo (y lo apaga una vez), y cada franja deja su trazo con su malla (issue #6)',
    (t) async {
      await start(t);
      await createNotebook(t, 'Franjas');
      final c = sheetCenter(t);
      expect(find.byTooltip('Decorador · tocá de nuevo para opciones'), findsOneWidget);
      await t.tap(find.byTooltip('Decorador · tocá de nuevo para opciones'));
      await settle(t);
      expect(editor(t).ts.tool, Tool.paint);
      var y = -150.0;
      final fondos = ['8fd8e0', 'e3cfa0', 'c9b3ec', 'f8c4a0', 'a8e2c4'];
      final estilos = ['brush', 'hl', 'marker', 'brush'];
      var i = 0;
      for (final id in ['paint-stars', 'paint-hearts', 'paint-moons', 'paint-clouds']) {
        await t.tap(find.byTooltip('Decorador · tocá de nuevo para opciones'));
        await settle(t);
        expect(find.byKey(const Key('paintPreview')), findsOneWidget);
        await t.ensureVisible(find.byKey(Key('paintShape-$id')));
        await t.tap(find.byKey(Key('paintShape-$id')));
        await settle(t);
        expect(editor(t).ts.paint.tip, id);
        await t.ensureVisible(find.byKey(Key('paintSt-${estilos[i]}')));
        await t.tap(find.byKey(Key('paintSt-${estilos[i]}')));
        await settle(t);
        expect(editor(t).ts.paintParams.style, estilos[i]);
        final hexFondo = find.byKey(const Key('colorHex')).first; // el del fondo (el de las formitas va después)
        await t.ensureVisible(hexFondo);
        await t.enterText(hexFondo, fondos[i]);
        await settle(t);
        expect(editor(t).ts.paint.color, '#${fondos[i]}');
        if (i == 3) {
          await t.ensureVisible(find.byKey(const Key('paintBgSwitch')));
          await t.tap(find.byKey(const Key('paintBgSwitch'))); // apaga el fondo: quedan formas y brillo
          await settle(t);
          expect(editor(t).ts.paintParams.bg, false);
        }
        // cierra el panel desde adentro (no a ciegas sobre la cortina)
        Navigator.of(t.element(find.byKey(const Key('paintPreview')))).pop();
        await settle(t);
        expect(find.byKey(const Key('paintPreview')), findsNothing);
        final before = editor(t).doc.strokes.length;
        await stylusLine(t, c + Offset(-100, y), c + Offset(100, y));
        y += 70;
        expect(editor(t).doc.strokes.length, before + 1, reason: id);
        final s = editor(t).doc.strokes.values.last;
        expect(s.k, id);
        expect(s.c, '#${fondos[i]}');
        expect(s.pp, isNotNull);
        expect(s.pp!.style, estilos[i]);
        expect(s.ensureMesh()!.vertexCount, greaterThan(0));
        i++;
      }
      expect(editor(t).doc.strokes.values.last.pp!.bg, false);
      await t.tap(find.byKey(const Key('back')));
      await settle(t, 1200);
    },
  );

  testWidgets(
    'lápiz: elige cada punta nueva desde el panel (punteado, discontinuo, tiza, biselado, neón, doble línea), dibuja y el trazo queda con su punta y su malla (issue #26)',
    (t) async {
      await start(t);
      await createNotebook(t, 'Puntas');
      final c = sheetCenter(t);
      var y = -170.0;
      for (final id in ['dotted', 'dashed', 'chalk', 'chisel', 'neon', 'double']) {
        await t.tap(find.byTooltip('Lápiz · tocá de nuevo para opciones'));
        await settle(t);
        await t.ensureVisible(find.byKey(Key('tip-$id')));
        await t.tap(find.byKey(Key('tip-$id')));
        await settle(t);
        expect(editor(t).ts.pen.tip, id);
        // cierra el panel desde adentro (no a ciegas sobre la cortina)
        Navigator.of(t.element(find.byKey(Key('tip-$id')))).pop();
        await settle(t);
        expect(find.byKey(Key('tip-$id')), findsNothing);
        final before = editor(t).doc.strokes.length;
        await stylusLine(t, c + Offset(-100, y), c + Offset(100, y));
        y += 60;
        expect(editor(t).doc.strokes.length, before + 1, reason: id);
        final s = editor(t).doc.strokes.values.last;
        expect(s.k, id);
        expect(s.ensureMesh()!.vertexCount, greaterThan(0), reason: id);
      }
      await t.tap(find.byKey(const Key('back')));
      await settle(t, 1200);
    },
  );

  testWidgets('panel del lápiz: con todas las puntas entra entero en horizontal, en los tres lados de la barra', (
    t,
  ) async {
    await start(t);
    t.view.physicalSize = const Size(1333.4, 752) * t.view.devicePixelRatio;
    t.platformDispatcher.textScaleFactorTestValue = 1.1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await settle(t);
    await createNotebook(t, 'PanelLapiz');
    final ts = editor(t).ts;
    final screen = Offset.zero & (t.view.physicalSize / t.view.devicePixelRatio);
    for (final dock in ['top', 'left', 'right']) {
      ts.dock = dock;
      await settle(t);
      await t.tap(find.byTooltip('Lápiz · tocá de nuevo para opciones'));
      await settle(t);
      final scroll = find.ancestor(of: find.byKey(const Key('tip-pen')), matching: find.byType(Scrollable));
      expect(scroll, findsWidgets, reason: dock);
      for (final id in [for (final (id, _) in tips) id]) {
        final r = t.getRect(find.byKey(Key('tip-$id')));
        expect(screen.contains(r.topLeft) && screen.contains(r.bottomRight), isTrue, reason: '$dock: punta $id en $r');
      }
      for (final k in [const Key('eyedropper'), const Key('shapeSnapSwitch')]) {
        final r = t.getRect(find.byKey(k));
        expect(screen.contains(r.topLeft) && screen.contains(r.bottomRight), isTrue, reason: '$dock: $k en $r');
      }
      expect(
        t.state<ScrollableState>(scroll.first).position.maxScrollExtent,
        0,
        reason: '$dock: el panel entra sin scroll',
      );
      await t.tapAt(const Offset(4, 600)); // cierra el panel
      await settle(t);
    }
    expect(t.takeException(), isNull);
  });

  testWidgets('favorito y bloqueo con PIN', (t) async {
    await start(t);
    await createNotebook(t, 'Secreto');
    await tapMoreIcon(t, 'fav');
    await tapMoreIcon(t, 'lock');
    await t.enterText(find.byKey(const Key('pinField')), '1234');
    await t.tap(find.byKey(const Key('pinOk')));
    await settle(t, 600);
    await t.enterText(find.byKey(const Key('pinField')), '1234');
    await t.tap(find.byKey(const Key('pinOk')));
    await settle(t, 600);

    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
    final nb = await savedNotebook('Secreto');
    expect(nb.favorite, isTrue);
    expect(nb.pin, hashPin('1234'));
    expect(find.byKey(Key('fav-${nb.id}')), findsOneWidget);

    // PIN incorrecto: no entra
    await t.tap(find.byKey(const Key('nb-Secreto')));
    await settle(t);
    await t.enterText(find.byKey(const Key('pinField')), '0000');
    await t.tap(find.byKey(const Key('pinOk')));
    await settle(t, 800);
    expect(find.byKey(const Key('nbTitle')), findsNothing);

    // PIN correcto: entra
    await t.tap(find.byKey(const Key('nb-Secreto')));
    await settle(t);
    await t.enterText(find.byKey(const Key('pinField')), '1234');
    await t.tap(find.byKey(const Key('pinOk')));
    await settle(t, 1200);
    expect(find.byKey(const Key('nbTitle')), findsOneWidget);
  });

  testWidgets(
    'figuras inteligentes: un círculo a mano con el lápiz quieto se convierte, se agranda arrastrando, el interruptor la apaga (issue #3)',
    (t) async {
      await start(t);
      await createNotebook(t, 'Figuras');
      final p = docToScreen(t);
      final ed = editor(t);
      // todo dentro de la parte visible de la hoja (ver el test de la selección)
      final view = t.getRect(find.byType(PageEditor)), origin = p(Offset.zero);
      final visH = view.height / ed.scale;
      final cy = (view.top - origin.dy) / ed.scale + visH * .4, r = min(90.0, visH * .22);
      final center = Offset(400, cy);

      /// círculo a mano (40 puntos, ruido determinístico) y se queda quieto ~800 ms reales; devuelve el lápiz apoyado
      Future<TestGesture> circleAndHold() async {
        Offset pt(int i) {
          final a = 2 * pi * i / 40, k = 1 + .02 * sin(i * 2.3);
          return p(center + Offset(cos(a), sin(a)) * r * k);
        }

        final g = await t.startGesture(pt(0), kind: PointerDeviceKind.stylus);
        for (var i = 1; i <= 41; i++) {
          await g.moveTo(pt(i % 40 == 0 ? 0 : i));
          await t.pump(const Duration(milliseconds: 16));
        }
        final end = DateTime.now().add(const Duration(milliseconds: 800));
        while (DateTime.now().isBefore(end)) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await t.pump();
        }
        return g;
      }

      var g = await circleAndHold();
      expect(ed.snappedKind, ShapeKind.circle);
      final w0 = ed.live!.bounds.width;
      // alejar el lápiz del centro agranda la figura
      final from = p(center + Offset(r, 0));
      for (var i = 1; i <= 5; i++) {
        await g.moveTo(from + Offset(i * 12.0, 0));
        await t.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await settle(t);
      expect(ed.snappedKind, isNull, reason: 'al soltar se limpia');
      expect(ed.doc.strokes.length, 1);
      expect(ed.doc.strokes.values.single.bounds.width, greaterThan(w0 + 5));

      await t.tap(find.byTooltip('Deshacer'));
      await settle(t);
      expect(ed.doc.strokes, isEmpty);

      // apagar el interruptor en el panel del lápiz
      await t.tap(find.byTooltip('Lápiz · tocá de nuevo para opciones'));
      await settle(t);
      expect(ed.ts.shapeSnap, isTrue);
      await t.ensureVisible(find.byKey(const Key('shapeSnapSwitch')));
      await t.tap(find.byKey(const Key('shapeSnapSwitch')));
      await settle(t);
      expect(ed.ts.shapeSnap, isFalse);
      Navigator.of(t.element(find.byKey(const Key('shapeSnapSwitch')))).pop();
      await settle(t);
      expect(find.byKey(const Key('shapeSnapSwitch')), findsNothing);

      g = await circleAndHold();
      expect(ed.snappedKind, isNull);
      await g.up();
      await settle(t);
      expect(ed.doc.strokes.length, 1);
      final s = ed.doc.strokes.values.single;
      // a mano quedan los ~42 puntos del gesto; la figura limpia tiene uno cada 2 unidades (más de 100 con este radio)
      expect(s.n, inInclusiveRange(30, 60), reason: 'sigue siendo el trazo a mano');
    },
  );

  testWidgets(
    'rueda de color: tocar un favorito del panel y mover la rueda o el hex lo edita (se ve en la barra); + suma y mantener apretado borra',
    (t) async {
      await start(t);
      await createNotebook(t, 'Selector');
      final ts = editor(t).ts;
      final antes = List<String>.from(ts.favorites);
      await t.tap(find.byTooltip('Lápiz · tocá de nuevo para opciones'));
      await settle(t);
      expect(find.byKey(const Key('favEdit')), findsNothing);
      await t.ensureVisible(find.byKey(const ValueKey('panelFav-0')));
      await t.tap(find.byKey(const ValueKey('panelFav-0')));
      await settle(t);
      final wheel = find.byKey(const Key('colorWheel'));
      await t.ensureVisible(wheel);
      await settle(t);
      final c = t.getCenter(wheel);
      final r = t.getSize(wheel).width / 2 - 11;
      await t.dragFrom(c + Offset(r, 0), Offset(-r, r)); // por el anillo, de las 3 a las 6 en punto
      await settle(t);
      final nuevo = ts.pen.color;
      expect(nuevo, isNot(antes[0]));
      expect(ts.favorites[0], nuevo, reason: 'la rueda edita el favorito elegido');
      await t.enterText(find.byKey(const Key('colorHex')), 'AB3C5D');
      await settle(t);
      expect(ts.favorites[0], '#ab3c5d');
      expect(ts.favorites.sublist(1), antes.sublist(1));
      // + suma un favorito con el color actual
      await t.ensureVisible(find.byKey(const ValueKey('panelFavAdd')));
      await t.tap(find.byKey(const ValueKey('panelFavAdd')));
      await settle(t);
      expect(ts.favorites.length, 5);
      expect(ts.favSel, 4);
      // mantener apretado el segundo: aparece Borrar color
      await t.ensureVisible(find.byKey(const ValueKey('panelFav-1')));
      await holdOn(t, find.byKey(const ValueKey('panelFav-1')));
      await settle(t);
      await t.tap(find.byKey(const ValueKey('panelFavDelete')));
      await settle(t);
      expect(ts.favorites.length, 4);
      expect(ts.favorites, ['#ab3c5d', antes[2], antes[3], '#ab3c5d']);
      expect(ts.favSel, 3, reason: 'el elegido corrió un lugar');
      await t.tapAt(const Offset(4, 600)); // cierra el panel
      await settle(t);
      expect(find.byKey(const Key('colorWheel')), findsNothing);
      final dot = find.descendant(
        of: find.byKey(const ValueKey('fav-0')),
        matching: find.byWidgetPredicate(
          (w) => w is Container && (w.decoration as BoxDecoration?)?.color == parseColor('#ab3c5d'),
        ),
      );
      expect(dot, findsOneWidget, reason: 'la barra muestra el color nuevo');
      await t.tap(find.byKey(const Key('back')));
      await settle(t, 1200);
    },
  );

  testWidgets('selector de color: se escribe en RGB y el formato queda elegido (#83)', (t) async {
    await start(t);
    await createNotebook(t, 'Formato');
    final ed = editor(t);
    Future<void> abrir() async {
      await t.tap(find.byTooltip('Lápiz · tocá de nuevo para opciones'));
      await settle(t);
    }

    await abrir();
    await t.ensureVisible(find.text('RGB'));
    await t.tap(find.text('RGB'));
    await settle(t);
    await t.enterText(find.byKey(const Key('colorHex')), '255, 0, 0');
    await t.testTextInput.receiveAction(TextInputAction.done);
    await settle(t);
    expect(ed.ts.pen.color, '#ff0000');
    expect(ed.ts.colorFormat, 'rgb');
    await t.tapAt(const Offset(4, 600)); // cierra el panel
    await settle(t);
    expect(find.byKey(const Key('colorWheel')), findsNothing);
    await abrir();
    await t.ensureVisible(find.byKey(const Key('colorHex')));
    expect(t.widget<TextField>(find.byKey(const Key('colorHex'))).controller!.text, '255, 0, 0');
    expect(ed.ts.colorFormat, 'rgb');
    await t.tapAt(const Offset(4, 600));
    await settle(t);
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
  });

  testWidgets('cuentagotas: toma el color de un trazo, lo deja en el lápiz y vuelve a abrir el panel', (t) async {
    await start(t);
    await createNotebook(t, 'Cuentagotas');
    final ed = editor(t);
    final ts = ed.ts;
    ts.pen
      ..color = '#b91c1c'
      ..width = 14;
    final c = sheetCenter(t);
    await stylusLine(t, c, c + const Offset(150, 0));
    expect(ed.doc.strokes.length, 1);
    ts.setColor('#1d4ed8'); // otro color
    await t.tap(find.byTooltip('Lápiz · tocá de nuevo para opciones'));
    await settle(t);
    await t.tap(find.byKey(const Key('eyedropper')));
    await settle(t, 800);
    expect(find.text('Tocá la hoja para tomar un color'), findsOneWidget);
    expect(find.byKey(const Key('eyedropper')), findsNothing, reason: 'el panel se cerró');
    final g = await t.createGesture(kind: PointerDeviceKind.stylus);
    await g.down(c + const Offset(75, 0));
    await t.pump();
    expect(find.byKey(const Key('eyedropperLoupe')), findsOneWidget);
    await g.up();
    await settle(t, 600);
    expect(ts.pen.color, '#b91c1c', reason: 'el lápiz quedó con el color del trazo');
    expect(ed.doc.strokes.length, 1, reason: 'no dibujó nada');
    expect(find.byKey(const Key('eyedropper')), findsOneWidget, reason: 'vuelve el panel');
    await t.tapAt(const Offset(4, 600)); // cierra el panel
    await settle(t);
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
  });

  // ---------------- formas exactas (#38) ----------------
  testWidgets('formas: rectángulo con relleno pegado a la cuadrícula, con medida, manija y deshacer (issue #38)', (
    t,
  ) async {
    await start(t);
    await createNotebook(t, 'Formas');
    final ed = editor(t);
    ed.doc.sheets[0].setBg('grid');
    // ignore: invalid_use_of_protected_member
    ed.setState(() {});
    await settle(t, 600);

    await t.tap(find.byKey(const ValueKey('tool-shape')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('tool-shape'))); // de nuevo: abre las opciones
    await settle(t);
    await t.tap(find.byKey(const Key('shapeKind-rect')));
    await t.tap(find.byKey(const Key('shapeFillSwitch')));
    await settle(t);
    expect(ed.ts.shapeKind, 'rect');
    expect(ed.ts.shapeFill, isTrue);
    await t.tapAt(const Offset(4, 600)); // cierra el panel
    await settle(t);

    final p = docToScreen(t);
    await stylusDrag(t, p(const Offset(203, 307)), p(const Offset(498, 512)));
    expect(ed.doc.strokes.length, 1);
    final s = ed.doc.strokes.values.single;
    expect(s.fill, ed.ts.shapeFillColor);
    // las esquinas caen en la cuadrícula de 5 mm
    final xs = gridXs(5), ys = gridYs(5);
    bool onGrid(double x, double y) => xs.any((v) => (v - x).abs() < .5) && ys.any((v) => (v - y).abs() < .5);
    expect(onGrid(s.pts[0], s.pts[1]), isTrue, reason: 'primera esquina');
    final b = s.bounds.deflate(s.w * 1.6);
    expect(onGrid(b.right, b.bottom), isTrue, reason: 'esquina opuesta');
    expect(find.byKey(const Key('shapeMeasure')), findsOneWidget);
    expect(find.textContaining('×'), findsOneWidget);

    // una manija cambia la medida
    final texto = (t.widget(
      find.descendant(of: find.byKey(const Key('shapeMeasure')), matching: find.byType(Text)),
    ) as Text).data;
    final c = t.getCenter(find.byKey(const ValueKey('shapeHandle-2')));
    await stylusDrag(t, c, c + const Offset(90, 70));
    final texto2 = (t.widget(
      find.descendant(of: find.byKey(const Key('shapeMeasure')), matching: find.byType(Text)),
    ) as Text).data;
    expect(texto2, isNot(texto));
    expect(ed.doc.strokes.length, 1);

    // deshacer: vuelve al antes de la manija; otra vez, y la forma desaparece
    ed.undo();
    await settle(t);
    expect(ed.doc.strokes.values.single.pts, s.pts);
    ed.undo();
    await settle(t);
    expect(ed.doc.strokes, isEmpty);
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
  });

  testWidgets('formas: la recta con el dedo dibuja una recta y no scrollea (issue #38)', (t) async {
    await start(t);
    await createNotebook(t, 'FormasDedo');
    final ed = editor(t);
    await t.tap(find.byKey(const ValueKey('tool-shape')));
    await settle(t);
    await t.tap(find.byKey(const ValueKey('tool-shape')));
    await settle(t);
    await t.tap(find.byKey(const Key('shapeKind-line')));
    await settle(t);
    await t.tapAt(const Offset(4, 600));
    await settle(t);
    expect(ed.ts.shapeKind, 'line');

    final y0 = ed.scroll.offset;
    final p = docToScreen(t);
    final a = p(const Offset(200, 400)), b = p(const Offset(600, 480));
    final g = await t.startGesture(a, kind: PointerDeviceKind.touch);
    for (var i = 1; i <= 10; i++) {
      await g.moveTo(Offset.lerp(a, b, i / 10)!);
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await settle(t, 400);
    expect(ed.doc.strokes.length, 1);
    expect(ed.scroll.offset, y0, reason: 'un dedo no scrollea con las formas');
    expect(find.textContaining('mm ·'), findsOneWidget, reason: 'largo y ángulo');
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
  });

  testWidgets('puntero láser: deja una estela que se borra sola y no guarda nada en la hoja (OpenNote-tareas#21)', (
    t,
  ) async {
    await start(t);
    await createNotebook(t, 'Láser');
    final ed = editor(t);
    final n0 = ed.doc.strokes.length;
    final penColor = ed.ts.pen.color;
    await t.tap(find.byTooltip('Puntero láser · se borra solo'));
    await settle(t);
    expect(ed.ts.tool, Tool.laser);
    await t.tap(find.byKey(const ValueKey('fav-1')));
    await settle(t);
    expect(ed.ts.laser.color, ed.ts.laserFav[1]);
    expect(ed.ts.pen.color, penColor, reason: 'elegir el color del láser no toca el lápiz');
    final p = docToScreen(t);
    final a = p(const Offset(200, 400)), b = p(const Offset(600, 480));
    final g = await t.startGesture(a, kind: PointerDeviceKind.stylus);
    for (var i = 1; i <= 10; i++) {
      await g.moveTo(Offset.lerp(a, b, i / 10)!);
      await t.pump(const Duration(milliseconds: 16));
    }
    expect(ed.laser.trails, isNotEmpty, reason: 'con el lápiz apoyado hay estela');
    await g.up();
    await t.pump(const Duration(seconds: 1)); // la estela dura ~0,7 s
    await settle(t);
    expect(ed.laser.trails, isEmpty);
    expect(ed.doc.strokes.length, n0, reason: 'el láser no deja nada en la hoja');
    expect(ed.history.canUndo, isFalse, reason: 'ni hay nada que deshacer');
    await t.tap(find.byKey(const ValueKey('tool-pen')));
    await settle(t);
    expect(ed.ts.tool, Tool.pen);
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
  });

  testWidgets('barra personalizable: esconder herramientas desde el engranaje de la barra y restablecer (#72)', (t) async {
    await start(t);
    await createNotebook(t, 'Barra');
    expect(find.byKey(const ValueKey('tool-laser')), findsOneWidget);
    expect(find.byKey(const Key('barColors')), findsOneWidget);
    await t.tap(find.byKey(const Key('toolCustomize')));
    await settle(t);
    expect(find.byKey(const Key('toolbarCustomize')), findsOneWidget);
    for (final n in ['laser', 'title', 'colors']) {
      await t.ensureVisible(find.byKey(ValueKey('barShow-$n')));
      await settle(t, 200);
      await t.tap(find.byKey(ValueKey('barShow-$n')));
    }
    await settle(t);
    await t.tap(find.byKey(const Key('toolbarCustomizeDone')));
    await settle(t, 600);
    expect(find.byKey(const ValueKey('tool-laser')), findsNothing);
    expect(find.byKey(const ValueKey('tool-title')), findsNothing);
    expect(find.byKey(const ValueKey('tool-pen')), findsOneWidget);
    expect(find.byKey(const Key('barColors')), findsNothing);

    await t.tap(find.byKey(const Key('toolCustomize')));
    await settle(t);
    await t.tap(find.byKey(const Key('toolbarCustomizeReset')));
    await settle(t);
    await t.tap(find.byKey(const Key('toolbarCustomizeDone')));
    await settle(t, 600);
    expect(find.byKey(const ValueKey('tool-laser')), findsOneWidget);
    expect(find.byKey(const ValueKey('tool-title')), findsOneWidget);
    expect(find.byKey(const Key('barColors')), findsOneWidget);
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
  });
}
