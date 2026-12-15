// Casos de integración: sheet_style. Los registra app_test.dart (un solo arranque de la app para todos).

import 'dart:io';

import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/data/storage.dart';
import 'package:apuntes/io/media_import.dart';
import 'package:apuntes/io/templates.dart';
import 'package:apuntes/shared/tool_labels.dart';
import 'package:apuntes/shared/widgets/backgrounds.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:image/image.dart' as img;
import 'package:material_ui/material_ui.dart';

import '../helpers.dart';
import '../tablet_sim.dart';

/// Registra los casos de sheet_style.
void sheetStyleTests() {
  testWidgets('estilo de hoja: esta hoja y todo el cuaderno', (t) async {
    await start(t);
    await createNotebook(t, 'Estilo');
    await tapV(t, find.byKey(const Key('pagesBtn')));
    await settle(t, 600);
    await tapV(t, find.byKey(const Key('addPage')));
    await settle(t, 800);

    // solo la hoja que se ve (la 2, que acaba de agregarse)
    await openMore(t, 'Estilo de hoja');
    await tapV(t, find.byKey(const Key('applySheet')));
    await tapV(t, find.byKey(const Key('size-a3')));
    await tapV(t, find.text('Cuadriculado'));
    await settle(t, 300);
    await tapV(t, find.byKey(const Key('spacing-7')));
    await tapV(t, find.byTooltip('Crema'));
    await settle(t);
    await tapV(t, find.byKey(const Key('styleOk')));
    await settle(t, 1200);

    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
    var nb = await savedNotebook('Estilo');
    expect([nb.sheets[0].bg, nb.sheets[0].spacing], ['lined', 8.0], reason: 'la otra hoja no cambia');
    expect([nb.sheets[1].bg, nb.sheets[1].paper, nb.sheets[1].spacing], ['grid', '#fbf3e0', 7.0]);
    expect([nb.bg, nb.spacing], ['lined', 8.0], reason: 'las hojas nuevas siguen igual');
    expect([nb.sheets[0].size, nb.sheets[1].size, nb.size], ['a4', 'a3', 'a4'], reason: 'el tamaño es por hoja');
    expect(
      textLine('grid', 7, size: 'a3'),
      lessThan(textLine('grid', 7)),
      reason: 'en A3 el renglón es más chico en unidades',
    );

    // todo el cuaderno (es lo que viene marcado), y también las hojas nuevas
    await tapV(t, find.byKey(const Key('nb-Estilo')));
    await settle(t, 1200);
    await openMore(t, 'Estilo de hoja');
    await tapV(t, find.byKey(const Key('applyAll')));
    await tapV(t, find.byKey(const Key('size-a4'))); // se vuelve a A4 para todo el cuaderno
    await tapV(t, find.text('Rayado'));
    await settle(t, 300);
    await tapV(t, find.byKey(const Key('spacing-10')));
    await tapV(t, find.byTooltip('Celeste'));
    await settle(t);
    await tapV(t, find.byKey(const Key('styleOk')));
    await settle(t, 1200);

    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
    nb = await savedNotebook('Estilo');
    expect(nb.sheets.length, 2);
    expect([nb.bg, nb.paper, nb.spacing], ['lined', '#eaf3fb', 10.0], reason: 'también el estilo de las hojas nuevas');
    for (final sheet in nb.sheets) {
      expect([sheet.bg, sheet.paper, sheet.spacing, sheet.size], ['lined', '#eaf3fb', 10.0, 'a4']);
    }
  });

  testWidgets('estilo de hoja: en horizontal entra sin scroll, en columnas', (t) async {
    await start(t);
    // tablet en horizontal (1333 x 752 lógicos) con la letra del sistema al 110 %
    t.view.physicalSize = const Size(1333.4, 752) * t.view.devicePixelRatio;
    t.platformDispatcher.textScaleFactorTestValue = 1.1;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    await settle(t);
    await createNotebook(t, 'Horizontal');
    await openMore(t, 'Estilo de hoja');

    final dialog = find.byType(AlertDialog);
    final scroll = find.descendant(of: dialog, matching: find.byType(Scrollable));
    final pos = t.state<ScrollableState>(scroll.first).position;
    expect(pos.maxScrollExtent, 0, reason: 'el diálogo entra entero, sin scroll');
    final screen = Offset.zero & (t.view.physicalSize / t.view.devicePixelRatio);
    for (final k in ['applyAll', 'styleOk']) {
      final r = t.getRect(find.byKey(Key(k)));
      expect(
        screen.contains(r.topLeft) && screen.contains(r.bottomRight),
        isTrue,
        reason: '$k dentro de la pantalla: $r',
      );
    }
    final dx = (t.getCenter(find.byKey(const Key('size-a4'))).dx - t.getCenter(find.byKey(const Key('applyAll'))).dx)
        .abs();
    expect(dx, greaterThan(200), reason: 'tamaño y "Aplicar a" van en columnas distintas');

    await t.tap(find.text('Cancelar'));
    await settle(t, 600);
    expect(t.takeException(), isNull);
  });

  testWidgets('diálogos: no cambian de tamaño al cambiar opciones', (t) async {
    await start(t);
    final dpr = t.view.devicePixelRatio;
    addTearDown(t.view.resetPhysicalSize);
    addTearDown(t.platformDispatcher.clearTextScaleFactorTestValue);
    // tablet en horizontal (1333 x 752 lógicos) con la letra del sistema al 110 %
    t.view.physicalSize = const Size(1333.4, 752) * dpr;
    t.platformDispatcher.textScaleFactorTestValue = 1.1;
    await settle(t);

    // el AlertDialog ocupa toda la pantalla: lo que mide el diálogo es su Material
    final dlg = find.descendant(of: find.byType(AlertDialog), matching: find.byType(Material)).first;

    /// Hace cada paso y exige que [box] mida exactamente lo mismo que al principio.
    Future<void> fixed(String what, Finder box, List<(String, Future<void> Function())> steps) async {
      expect(box, findsWidgets, reason: what);
      final r0 = t.getRect(box.last);
      for (final (name, step) in steps) {
        await step();
        await settle(t, 200);
        expect(t.takeException(), isNull, reason: '$what: $name');
        expect(box, findsWidgets, reason: '$what: $name');
        expect(t.getRect(box.last), r0, reason: '$what: cambió de tamaño al hacer "$name"');
      }
    }

    // ---- crear cuaderno: Hojas <-> Lienzo infinito ----
    await t.tap(find.byKey(const Key('new')));
    await settle(t);
    await t.tap(find.byKey(const Key('newNotebook')));
    await settle(t);
    // el teclado (que abre el autofocus del nombre) achica el diálogo cuando termina de aparecer: se cierra antes de medir
    FocusManager.instance.primaryFocus?.unfocus();
    await settle(t, 800);
    await fixed('crear cuaderno', dlg, [
      for (final k in ['nbKindCanvas', 'nbKindSheets', 'nbKindCanvas', 'nbKindSheets'])
        (k, () => t.tap(find.byKey(Key(k)))),
    ]);
    await t.tap(find.text('Cancelar'));
    await settle(t, 600);
    await createNotebook(t, 'Fijos');

    // ---- estilo de hoja: fondos, plantillas, tamaños, espaciado y papel; en horizontal y en vertical ----
    Future<void> styleDialog(String orient) async {
      await openMore(t, 'Estilo de hoja');
      final bgs = [for (final (v, _, _) in backgrounds) v, for (final (v, _, _) in templates) v];
      await fixed('estilo de hoja ($orient)', dlg, [
        for (final v in ['lined', 'polar', 'grid', 'blank', 'dots', 'cornell', 'staff', 'todo', 'mm', 'lined'])
          ('fondo $v', () => pickBg(t, v)),
        for (final v in bgs) ('fondo $v', () => pickBg(t, v)),
        for (final sz in ['a5', 'a3', 'a4']) ('tamaño $sz', () => tapV(t, find.byKey(Key('size-$sz')))),
        ('fondo grid', () => pickBg(t, 'grid')),
        ('espaciado 7', () => tapV(t, find.byKey(const Key('spacing-7')))),
        ('espaciado 5', () => tapV(t, find.byKey(const Key('spacing-5')))),
        ('fondo lined', () => pickBg(t, 'lined')),
        ('espaciado 10', () => tapV(t, find.byKey(const Key('spacing-10')))),
        for (final c in ['Crema', 'Celeste', 'Blanco']) ('papel $c', () => tapV(t, find.byTooltip(c))),
        ('esta hoja', () => tapV(t, find.byKey(const Key('applySheet')))),
        ('todo el cuaderno', () => tapV(t, find.byKey(const Key('applyAll')))),
        ('fondo polar', () => pickBg(t, 'polar')),
        ('tamaño a5', () => tapV(t, find.byKey(const Key('size-a5')))),
      ]);
      await tapV(t, find.text('Cancelar'));
      await settle(t, 600);
    }

    // ---- paneles de las herramientas ----
    Future<void> panels(String orient) async {
      final ts = editor(t).ts;
      final panel = find.byWidgetPredicate((w) => w is Material && w.elevation == 12);
      Future<void> open(String tip, Tool tool) async {
        if (ts.tool != tool) {
          await t.tap(find.byTooltip('$tip · tocá de nuevo para opciones'));
          await settle(t);
        }
        await t.tap(find.byTooltip('$tip · tocá de nuevo para opciones'));
        await settle(t);
      }

      Future<void> close() async {
        await t.tapAt(const Offset(4, 600));
        await settle(t);
      }

      await open('Lápiz', Tool.pen);
      await fixed('panel del lápiz ($orient)', panel, [
        for (final (id, _) in tips) ('punta $id', () => tapV(t, find.byKey(Key('tip-$id')))),
        ('figuras inteligentes', () => tapV(t, find.byKey(const Key('shapeSnapSwitch')))),
        ('figuras inteligentes', () => tapV(t, find.byKey(const Key('shapeSnapSwitch')))),
        ('favorito', () => tapV(t, find.byKey(const ValueKey('panelFav-0')))),
      ]);
      await close();

      await open('Resaltador', Tool.hl);
      await fixed('panel del resaltador ($orient)', panel, [
        ('figuras inteligentes', () => tapV(t, find.byKey(const Key('shapeSnapSwitch')))),
        ('figuras inteligentes', () => tapV(t, find.byKey(const Key('shapeSnapSwitch')))),
        ('favorito', () => tapV(t, find.byKey(const ValueKey('panelFav-0')))),
      ]);
      await close();

      await open('Decorador', Tool.paint);
      await fixed('panel del decorador ($orient)', panel, [
        for (final (id, _) in paintStyles) ('trazo $id', () => tapV(t, find.byKey(Key('paintSt-$id')))),
        for (final (id, _) in paintShapes) ('forma $id', () => tapV(t, find.byKey(Key('paintShape-$id')))),
        ('brillo', () => tapV(t, find.byKey(const Key('paintGlitterSwitch')))),
        ('formas', () => tapV(t, find.byKey(const Key('paintShapesSwitch')))),
        ('fondo', () => tapV(t, find.byKey(const Key('paintBgSwitch')))),
        ('formas', () => tapV(t, find.byKey(const Key('paintShapesSwitch')))),
        ('brillo', () => tapV(t, find.byKey(const Key('paintGlitterSwitch')))),
        ('fondo', () => tapV(t, find.byKey(const Key('paintBgSwitch')))),
        ('formas', () => tapV(t, find.byKey(const Key('paintShapesSwitch')))),
        ('formas', () => tapV(t, find.byKey(const Key('paintShapesSwitch')))),
      ]);
      await close();

      await t.tap(find.byKey(const ValueKey('tool-shape')));
      await settle(t);
      await t.tap(find.byKey(const ValueKey('tool-shape')));
      await settle(t);
      await fixed('panel de formas ($orient)', panel, [
        for (final (id, _) in shapeKinds) ('forma $id', () => tapV(t, find.byKey(Key('shapeKind-$id')))),
        ('forma rect', () => tapV(t, find.byKey(const Key('shapeKind-rect')))),
        ('relleno', () => tapV(t, find.byKey(const Key('shapeFillSwitch')))),
        ('forma line', () => tapV(t, find.byKey(const Key('shapeKind-line')))),
        ('relleno', () => tapV(t, find.byKey(const Key('shapeFillSwitch')))),
        ('cuadrícula', () => tapV(t, find.byKey(const Key('shapeGridSwitch')))),
        ('cuadrícula', () => tapV(t, find.byKey(const Key('shapeGridSwitch')))),
      ]);
      await close();
      ts.tool = Tool.pen;
      await settle(t);
    }

    await styleDialog('horizontal');
    await panels('horizontal');
    t.view.physicalSize = const Size(752, 1333.4) * dpr;
    await settle(t);
    await styleDialog('vertical');
    await panels('vertical');
    expect(t.takeException(), isNull);
  });

  // ---------------- fondos y plantillas (#31, #33) ----------------
  testWidgets('fondos nuevos: milimetrado y ejes cartesianos (issue #31)', (t) async {
    await start(t);
    await createNotebook(t, 'Fondos');
    await openMore(t, 'Estilo de hoja');
    await pickBg(t, 'mm');
    await tapV(t, find.byKey(const Key('applySheet')));
    await settle(t);
    await tapV(t, find.byKey(const Key('styleOk')));
    await settle(t, 800);
    expect(editor(t).doc.sheets[0].bg, 'mm');

    await openMore(t, 'Estilo de hoja');
    await pickBg(t, 'axes');
    await tapV(t, find.byKey(const Key('applySheet')));
    await settle(t);
    await tapV(t, find.byKey(const Key('spacing-7')));
    await settle(t);
    await tapV(t, find.byKey(const Key('styleOk')));
    await settle(t, 800);
    expect([editor(t).doc.sheets[0].bg, editor(t).doc.sheets[0].spacing], ['axes', 7.0]);
  });

  testWidgets(
    'estilo de hoja: los fondos menos usados van en el desplegable "Más" y el diálogo no cambia de tamaño al elegirlos',
    (t) async {
      await start(t);
      await createNotebook(t, 'Desplegable');
      await openMore(t, 'Estilo de hoja');
      expect(find.byKey(const Key('bg-lined')), findsOneWidget);
      expect(find.byKey(const Key('bgMore')), findsOneWidget);
      expect(find.byKey(const Key('bg-iso')), findsNothing, reason: 'los menos usados están dentro del desplegable');
      final antes = t.getSize(find.byType(AlertDialog));

      await pickBg(t, 'iso');
      await settle(t);
      expect(t.widget<ChoiceChip>(find.byKey(const Key('bgMore'))).selected, isTrue);
      expect(find.descendant(of: find.byKey(const Key('bgMore')), matching: find.text('Isométrico')), findsWidgets);
      expect(t.getSize(find.byType(AlertDialog)), antes, reason: 'el chip mide siempre lo mismo');

      await tapV(t, find.byKey(const Key('applySheet')));
      await settle(t);
      await tapV(t, find.byKey(const Key('styleOk')));
      await settle(t, 800);
      expect(editor(t).doc.sheets[0].bg, 'iso');
    },
  );

  testWidgets(
    'fondos y plantillas nuevos: isométrico, hexagonal, polar, semilog, caligrafía, storyboard, tablatura y diario (issue #25)',
    (t) async {
      await start(t);
      await createNotebook(t, 'Fondos nuevos');
      for (final bg in ['iso', 'hex', 'polar', 'semilog', 'calli', 'storyboard', 'guitartab', 'daily']) {
        await openMore(t, 'Estilo de hoja');
        await pickBg(t, bg);
        await tapV(t, find.byKey(const Key('applySheet')));
        await settle(t);
        if (bg == 'iso' || bg == 'hex') {
          await tapV(t, find.byKey(const Key('spacing-7')));
          await settle(t);
        }
        await tapV(t, find.byKey(const Key('styleOk')));
        await settle(t, 800);
        final m = editor(t).doc.sheets[0];
        expect(m.bg, bg);
        if (bg == 'iso' || bg == 'hex') expect(m.spacing, 7.0);
      }
    },
  );

  testWidgets('plantillas incluidas: aplicar una a la hoja y crear una hoja nueva con otra (issue #33)', (t) async {
    await start(t);
    await createNotebook(t, 'Plantillas');
    await openMore(t, 'Estilo de hoja');
    await pickBg(t, 'cornell');
    await tapV(t, find.byKey(const Key('applySheet')));
    await settle(t);
    await tapV(t, find.byKey(const Key('styleOk')));
    await settle(t, 800);
    expect(editor(t).doc.sheets[0].bg, 'cornell');

    await tapV(t, find.byKey(const Key('pagesBtn')));
    await settle(t, 600);
    await holdOn(t, find.byKey(const Key('thumb-1')));
    await settle(t, 500);
    await tapV(t, find.text('Hoja nueva con plantilla…'));
    await settle(t, 800);
    expect(find.text('Hoja nueva'), findsOneWidget);
    expect(find.byKey(const Key('applySheet')), findsNothing, reason: 'una hoja nueva no tiene "Aplicar a"');
    await pickBg(t, 'staff');
    await settle(t);
    await tapV(t, find.byKey(const Key('styleOk')));
    await settle(t, 900);
    expect(editor(t).doc.sheetCount, 2);
    expect([editor(t).doc.sheets[0].bg, editor(t).doc.sheets[1].bg], ['cornell', 'staff']);
  });

  testWidgets('plantillas propias: guardar una hoja como plantilla y usarla de fondo (issue #33)', (t) async {
    await start(t);
    await createNotebook(t, 'Propias');
    final c = sheetCenter(t);
    await stylusLine(t, c, c + const Offset(200, 0));
    await tapV(t, find.byKey(const Key('pagesBtn')));
    await settle(t, 600);
    await holdOn(t, find.byKey(const Key('thumb-1')));
    await settle(t, 500);
    await tapV(t, find.text('Guardar como plantilla'));
    await settle(t, 600);
    await tapV(t, find.byKey(const Key('tplSave')));
    await settle(t, 2000);

    final st = Storage(root: root);
    await st.init();
    final list = await readTemplates(st);
    expect(list.length, 1);
    final tpl = list.single;
    expect(File('${root.path}/templates/${tpl.id}.json').existsSync(), isTrue);
    expect(st.media(tpl.file).existsSync(), isTrue);

    await openMore(t, 'Estilo de hoja');
    await tapV(t, find.byKey(Key('tpl-${tpl.id}')));
    await tapV(t, find.byKey(const Key('applySheet')));
    await settle(t);
    await tapV(t, find.byKey(const Key('styleOk')));
    await settle(t, 1000);
    final m = editor(t).doc.sheets[0];
    expect([m.bg, m.image], ['image', tpl.file]);
    expect(find.byKey(ValueKey('bgImage-${m.id}')), findsOneWidget);
  });

  testWidgets('plantilla desde una imagen de la tablet: todo el cuaderno y hojas nuevas (issue #33)', (t) async {
    final saved = Pickers.bgImage;
    addTearDown(() => Pickers.bgImage = saved);
    final png = File('${root.path}/fondo.png')..writeAsBytesSync(img.encodePng(img.Image(width: 300, height: 400)));
    Pickers.bgImage = () async => png;
    await start(t);
    await createNotebook(t, 'Imagen');
    await openMore(t, 'Estilo de hoja');
    await tapV(t, find.byKey(const Key('tplFromImage')));
    await settle(t, 1500);
    await tapV(t, find.byKey(const Key('applyAll')));
    await settle(t);
    await tapV(t, find.byKey(const Key('styleOk')));
    await settle(t, 1000);
    final ed = editor(t);
    final file = ed.doc.nb.image;
    expect(file, isNotNull);
    expect(ed.doc.nb.bg, 'image');
    for (final m in ed.doc.sheets) {
      expect([m.bg, m.image], ['image', file]);
    }
    await tapV(t, find.byKey(const Key('pagesBtn')));
    await settle(t, 600);
    await tapV(t, find.byKey(const Key('addPage')));
    await settle(t, 900);
    expect(ed.doc.sheetCount, 2);
    expect([ed.doc.sheets[1].bg, ed.doc.sheets[1].image], ['image', file], reason: 'la hoja nueva sale con la imagen');
  });
}
