// Casos de integración: links_paste. Los registra app_test.dart (un solo arranque de la app para todos).

import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/data/system_clipboard.dart';
import 'package:apuntes/features/editor/page_editor/page_editor.dart';
import 'package:apuntes/features/editor/platform/link_open.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:image/image.dart' as pimg;
import 'package:material_ui/material_ui.dart';

import '../helpers.dart';
import '../tablet_sim.dart';

/// Registra los casos de links_paste.
void linksPasteTests() {
  testWidgets('menú de la hoja: solo "Pegar acá", y solo si hay algo copiado (issue #25)', (t) async {
    // el portapapeles del sistema de la tablet puede tener una imagen copiada: acá se lo da por vacío
    final hasImg = SystemClipboard.hasImage;
    SystemClipboard.hasImage = () async => false;
    addTearDown(() => SystemClipboard.hasImage = hasImg);
    await start(t);
    await createNotebook(t, 'Todo');
    final ed = editor(t);
    final st = Stroke('st0', 'pen', '#22211e', 2.6, [100, 200, .5, 500, 200, .5]);
    ed.doc.strokes[st.id] = st;
    ed.doc.markDirtyElement(st);
    // ignore: invalid_use_of_protected_member
    ed.setState(() {});
    await settle(t, 800);

    Future<void> mantener() async {
      final g = await t.startGesture(sheetCenter(t) + const Offset(0, 250)); // lugar vacío, debajo del trazo
      final end = DateTime.now().add(const Duration(milliseconds: 750));
      while (DateTime.now().isBefore(end)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await t.pump();
      }
      await g.up();
      await settle(t, 500);
    }

    // portapapeles vacío: no hay menú
    await mantener();
    expect(find.text('Pegar acá'), findsNothing);

    // con algo copiado: solo "Pegar acá"
    ed.ts.clipboard.strokes = [st];
    await mantener();
    expect(find.text('Pegar acá'), findsOneWidget);
    for (final x in [
      'Escribir acá',
      'Seleccionar todo',
      'Seleccionar todo el cuaderno',
      'Agregar hoja al final',
      'Zoom al ancho de la hoja',
    ]) {
      expect(find.text(x), findsNothing, reason: '"$x" ya no está en el menú');
    }
    await t.tap(find.text('Pegar acá'));
    await settle(t, 1000);
    expect(ed.doc.strokes.length, 2, reason: 'pegó una copia del trazo');
  });

  testWidgets('pegar imagen del sistema desde el menú de la hoja (issue #32)', (t) async {
    final png = Uint8List.fromList(pimg.encodePng(pimg.Image(width: 300, height: 200)));
    fakeClipboard(true, png);
    await start(t);
    await createNotebook(t, 'PegarImg');
    final ed = editor(t);
    final antes = ed.doc.items.length;

    await mantenerVacio(t);
    expect(
      find.text('Pegar acá'),
      findsOneWidget,
      reason: 'con una imagen en el sistema hay menú aunque no se copió nada',
    );
    await t.tap(find.text('Pegar acá'));
    await settle(t, 1200);
    expect(ed.doc.items.length, antes + 1);
    final it = ed.doc.items.values.firstWhere((i) => i.type == 'image');
    expect(it.w, 560);
    expect(it.h, closeTo(373.3, 1));
    expect(ed.widget.store.media(it.file!).existsSync(), isTrue, reason: 'la imagen quedó en media/');

    ed.undo();
    await settle(t, 600);
    expect(ed.doc.items.length, antes, reason: 'deshacer saca la imagen');
  });

  testWidgets('sin imagen en el sistema ni nada copiado no hay menú de pegar (issue #32)', (t) async {
    fakeClipboard(false, null);
    await start(t);
    await createNotebook(t, 'SinNada');
    await mantenerVacio(t);
    expect(find.text('Pegar acá'), findsNothing);
  });

  testWidgets('sin imagen en el sistema, "Pegar acá" pega lo copiado en la app (issue #32)', (t) async {
    fakeClipboard(false, null);
    await start(t);
    await createNotebook(t, 'PegarApp');
    final ed = editor(t);
    final st = Stroke('st0', 'pen', '#22211e', 2.6, [100, 200, .5, 500, 200, .5]);
    ed.doc.strokes[st.id] = st;
    ed.doc.markDirtyElement(st);
    // ignore: invalid_use_of_protected_member
    ed.setState(() {});
    await settle(t, 800);
    ed.ts.clipboard.strokes = [st];

    await mantenerVacio(t);
    expect(find.text('Pegar acá'), findsOneWidget);
    await t.tap(find.text('Pegar acá'));
    await settle(t, 1000);
    expect(ed.doc.strokes.length, 2, reason: 'pegó una copia del trazo');
    expect(ed.doc.items.values.where((i) => i.type == 'image'), isEmpty);
  });

  testWidgets(
    'link a una web: el dedo lo abre, el lápiz sigue escribiendo y deshacer saca el trazo y después el link (issue #34)',
    (t) async {
      final opened = <Uri>[];
      final prev = linkLauncher;
      linkLauncher = (u) async {
        opened.add(u);
        return true;
      };
      addTearDown(() => linkLauncher = prev);
      await start(t);
      await createNotebook(t, 'Links');
      final p = docToScreen(t);
      final ed = editor(t);
      await selectInkForLink(t, p);
      await t.tap(find.byKey(const Key('linkKindWeb')));
      await settle(t);
      await t.enterText(find.byKey(const Key('linkUrl')), 'ejemplo.com');
      await t.pump();
      await t.tap(find.byKey(const Key('linkOk')));
      await settle(t);
      final link = ed.doc.items.values.singleWhere((i) => i.type == 'link');
      expect(link.text, 'https://ejemplo.com');
      expect(find.byKey(ValueKey('link-${link.id}')), findsOneWidget, reason: 'la zona se marca en el editor');

      // con la herramienta del lápiz: el dedo abre
      await t.tap(find.byTooltip('Lápiz · tocá de nuevo para opciones'));
      await settle(t);
      expect(ed.sel.isEmpty, isTrue);
      await t.tapAt(p(link.rect.center));
      await settle(t);
      expect(opened, [Uri.parse('https://ejemplo.com')]);

      // el lápiz escribe encima y no abre
      await stylusLine(t, p(link.rect.center + const Offset(-80, 6)), p(link.rect.center + const Offset(80, 6)));
      expect(opened.length, 1);
      expect(ed.doc.strokes.length, 2, reason: 'el lápiz dibujó un trazo sobre el link');

      // deshacer: primero el trazo, después el link
      await t.tap(find.byTooltip('Deshacer'));
      await settle(t);
      expect(ed.doc.strokes.length, 1);
      expect(ed.doc.items.values.where((i) => i.type == 'link'), isNotEmpty);
      await t.tap(find.byTooltip('Deshacer'));
      await settle(t);
      expect(ed.doc.items.values.where((i) => i.type == 'link'), isEmpty);
    },
  );

  testWidgets('link a otra hoja: tocarlo con el dedo lleva a esa hoja (issue #34)', (t) async {
    await start(t);
    await createNotebook(t, 'LinkHoja');
    final ed = editor(t);
    ed.doc.addSheet();
    ed.doc.addSheet();
    // ignore: invalid_use_of_protected_member
    ed.setState(() {});
    await settle(t, 600);
    expect(ed.doc.sheetCount, 3);
    final p = docToScreen(t);
    await selectInkForLink(t, p);
    await t.tap(find.byKey(const Key('linkKindSheet')));
    await settle(t);
    await t.tap(find.byKey(Key('linkSheet-${ed.doc.sheets[2].id}')));
    await settle(t);
    await t.tap(find.byKey(const Key('linkOk')));
    await settle(t);
    final link = ed.doc.items.values.singleWhere((i) => i.type == 'link');
    expect(link.text, 'sheet:${ed.doc.sheets[2].id}');
    await t.tap(find.byTooltip('Lápiz · tocá de nuevo para opciones'));
    await settle(t);
    expect(ed.mostVisibleSheet, 0);
    await t.tapAt(p(link.rect.center));
    await settle(t, 1500);
    expect(ed.mostVisibleSheet, 2, reason: 'el link lleva a la hoja 3');
  });

  testWidgets('quitar y editar un link (issue #34)', (t) async {
    await start(t);
    await createNotebook(t, 'LinkQuitar');
    final p = docToScreen(t);
    final ed = editor(t);
    await selectInkForLink(t, p);
    await t.enterText(find.byKey(const Key('linkUrl')), 'ejemplo.com');
    await t.pump();
    await t.tap(find.byKey(const Key('linkOk')));
    await settle(t);
    final link = ed.doc.items.values.singleWhere((i) => i.type == 'link');

    // con la selección de herramienta, tocar el link con el dedo lo elige (no lo abre)
    await t.tap(find.byTooltip('Deseleccionar'));
    await settle(t);
    await t.tapAt(p(link.rect.center));
    await settle(t);
    expect(ed.sel.items, {link.id});
    expect(find.text('Link'), findsNothing, reason: 'un link no se vuelve a convertir en link');

    // editar: cambia el destino con un paso de deshacer
    await t.tap(find.text('Editar link'));
    await settle(t);
    await t.enterText(find.byKey(const Key('linkUrl')), 'otro.org/x');
    await t.pump();
    await t.tap(find.byKey(const Key('linkOk')));
    await settle(t);
    expect(ed.doc.items[link.id]!.text, 'https://otro.org/x');
    ed.undo();
    await settle(t);
    expect(ed.doc.items[link.id]!.text, 'https://ejemplo.com');

    // quitar
    if (ed.sel.items.isEmpty) {
      await t.tapAt(p(link.rect.center));
      await settle(t);
    }
    await t.tap(find.text('Quitar link'));
    await settle(t);
    expect(ed.doc.items.values.where((i) => i.type == 'link'), isEmpty);
    ed.undo();
    await settle(t);
    expect(ed.doc.items.values.where((i) => i.type == 'link'), isNotEmpty, reason: 'quitar se deshace');
  });
}
