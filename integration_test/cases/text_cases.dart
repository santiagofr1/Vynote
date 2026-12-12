// Casos de integración: text. Los registra app_test.dart (un solo arranque de la app para todos).

import 'dart:io';
import 'dart:math';

import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/data/media_import.dart';
import 'package:apuntes/data/storage.dart';
import 'package:apuntes/features/editor/page_editor/page_editor.dart';
import 'package:apuntes/features/editor/spell/spell_service.dart';
import 'package:apuntes/rendering/text_layout.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;

import '../helpers.dart';
import '../tablet_sim.dart';

/// Registra los casos de text.
void textTests() {
  testWidgets('nota adhesiva y búsqueda', (t) async {
    await start(t);
    await createNotebook(t, 'Notas');
    await t.tap(find.byKey(const Key('insert')));
    await settle(t);
    await t.tap(find.text('Nota adhesiva'));
    await settle(t, 600);
    // la nota se pone con un toque del lápiz en la hoja (#68)
    final put = await t.startGesture(sheetCenter(t), kind: PointerDeviceKind.stylus);
    await put.up();
    await settle(t, 600);
    final items = editor(t).doc.items.values;
    expect(items.length, 1);
    expect(items.first.type, 'sticky');

    // escribir en la nota (modo texto)
    await t.tap(find.byTooltip('Texto con teclado'));
    await settle(t);
    final field = find.descendant(
      of: find.byKey(ValueKey('sticky-${items.first.id}')),
      matching: find.byType(TextField),
    );
    await t.enterText(field, 'Ley de Ohm: V = I·R');
    await settle(t, 600);
    expect(items.first.text, 'Ley de Ohm: V = I·R');

    // buscar
    await openMore(t, 'Buscar');
    await t.enterText(find.byKey(const Key('searchField')), 'ohm');
    await settle(t, 1000);
    expect(find.byKey(Key('hit-${items.first.id}')), findsOneWidget);
    await t.tap(find.byKey(Key('hit-${items.first.id}')));
    await settle(t, 800);
    expect(editor(t).selI, contains(items.first.id), reason: 'al tocar el resultado queda seleccionado');
  });

  testWidgets('texto: el teclado abre al tocar la herramienta y la barra de formato aplica negrita', (t) async {
    await start(t);
    await createNotebook(t, 'Texto');
    await t.tap(find.byTooltip('Texto con teclado'));
    await settle(t, 600);
    final ed = editor(t);
    expect(ed.doc.texts.length, 1, reason: 'el tecladito crea el renglón solo');
    final b = ed.doc.texts.values.single;
    expect(ed.texts.editor(b.id)!.hasFocus, isTrue, reason: 'y lo enfoca: se abre el teclado');
    expect(find.byKey(const Key('fmt-bold')), findsOneWidget);

    final field = find.byKey(Key('para-${b.id}-0'));
    await t.enterText(field, 'hola mundo');
    await settle(t, 300);
    ed.texts.editor(b.id)!.fields[0].ctl.selection = const TextSelection(baseOffset: 1, extentOffset: 5);
    await t.pump();
    await t.tap(find.byKey(const Key('fmt-bold')));
    await settle(t, 300);
    expect(b.body.paras[0].runs.first.style.bold, isTrue);
    expect(b.body.paras[0].runs.first.text, 'hola');

    // volver y entrar: el formato quedó guardado
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1500);
    final nb = await savedNotebook('Texto');
    final s = Storage(root: root);
    await s.init();
    final saved = (await s.loadNotebook(nb)).texts.values.single;
    expect(saved.text, 'hola mundo');
    expect(saved.body.paras[0].runs.first.style.bold, isTrue);
  });

  testWidgets('texto: el corrector subraya la palabra mal escrita y la corrige desde el menú', (t) async {
    await start(t);
    await createNotebook(t, 'Corrector');
    await t.tap(find.byTooltip('Texto con teclado'));
    await settle(t, 600);
    final ed = editor(t);
    final b = ed.doc.texts.values.single;
    final field = find.byKey(Key('para-${b.id}-0'));
    await t.enterText(field, 'una aplicacion');
    await settle(t, 1500); // el debounce + el motor (la primera vez carga el diccionario)
    final ctl = ed.texts.editor(b.id)!.fields[0].ctl;
    final issue = issueAt(ctl.spell, 8);
    expect(issue, isNotNull, reason: 'el motor real marca "aplicacion"');
    expect(ctl.content.substring(issue!.start, issue.end), 'aplicacion');
    // la tablet simulada saca la palabra de la selección: el cursor queda al final de "aplicacion"
    ctl.selection = const TextSelection.collapsed(offset: 1 + 8);
    await t.pump();
    await settle(t, 300);
    // burbuja sobre la palabra: tocar la primera sugerencia la corrige
    expect(find.byKey(const Key('spellBubble')), findsOneWidget);
    await t.tap(find.byKey(const Key('spellSuggest-0')));
    await settle(t, 600);
    expect(ctl.content, 'una aplicación');
    expect(b.text, 'una aplicación');
    // el menú contextual sigue siendo una alternativa
    await t.enterText(field, 'una aplicacion');
    await settle(t, 1500);
    ctl.selection = const TextSelection.collapsed(offset: 1 + 8);
    await t.pump();
    t.state<EditableTextState>(find.descendant(of: field, matching: find.byType(EditableText))).showToolbar();
    await settle(t, 300);
    final menu = find.descendant(of: find.byType(AdaptiveTextSelectionToolbar), matching: find.text('aplicación'));
    expect(menu, findsOneWidget);
    await t.tap(menu);
    await settle(t, 600);
    expect(ctl.content, 'una aplicación');
  });

  testWidgets(
    'texto con teclado como en Word: va donde se toca, tocar debajo sigue el bloque y Ctrl+Shift+H resalta (issue #16)',
    (t) async {
      await start(t);
      await createNotebook(t, 'Word');
      final ed = editor(t);
      await t.tap(find.byTooltip('Texto con teclado'));
      await settle(t, 600);
      FocusManager.instance.primaryFocus?.unfocus(); // el bloque vacío del botón se borra solo
      await settle(t, 300);
      expect(ed.doc.texts, isEmpty);

      // en el margen de arriba, antes de la primera línea del rayado
      ed.tapTextAt(const Offset(150, 20));
      await settle(t, 400);
      var b = ed.doc.texts.values.single;
      expect(b.y, lessThan(mmToUnits(24)), reason: 'queda arriba de la primera línea');
      await t.enterText(find.byKey(Key('para-${b.id}-0')), 'hola');
      await settle(t, 300);
      FocusManager.instance.primaryFocus?.unfocus();
      await settle(t, 300);

      // justo debajo: sigue el mismo bloque
      final rect = textRect(b, ed.doc.lineAt(b.y));
      ed.tapTextAt(Offset(170, rect.bottom + 3));
      await settle(t, 400);
      expect(ed.doc.texts.length, 1);
      b = ed.doc.texts.values.single;
      expect(b.body.paras.length, 2);
      await t.enterText(find.byKey(Key('para-${b.id}-1')), 'chau');
      await settle(t, 300);

      // Ctrl+A y Ctrl+Shift+H: el párrafo queda resaltado
      await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyA);
      await t.sendKeyDownEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyEvent(LogicalKeyboardKey.keyH);
      await t.sendKeyUpEvent(LogicalKeyboardKey.shiftLeft);
      await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
      await settle(t, 300);
      expect(b.body.paras[1].runs.every((r) => r.style.highlight != null), isTrue);
      expect(b.body.paras[1].text, 'chau');
    },
  );

  testWidgets('texto: tamaño en puntos desde la barra, A+ / A- y queda guardado', (t) async {
    await start(t);
    await createNotebook(t, 'Tamaño');
    await t.tap(find.byTooltip('Texto con teclado'));
    await settle(t, 600);
    final ed = editor(t);
    final b = ed.doc.texts.values.single;
    final be = ed.texts.editor(b.id)!;
    final line = ed.doc.lineAt(b.y);
    await t.enterText(find.byKey(Key('para-${b.id}-0')), 'hola mundo');
    await settle(t, 300);
    expect(textRect(b, line).height, closeTo(line, 1), reason: 'letra automática: un renglón');

    // seleccionar "hola", elegir 24 pt en la lista
    be.fields[0].ctl.selection = const TextSelection(baseOffset: 1, extentOffset: 5);
    await t.pump();
    await t.tap(find.byKey(const Key('fmt-size')));
    await t.pump();
    await t.tap(find.byKey(const Key('fmt-size-24')));
    await settle(t, 300);
    expect(b.body.paras[0].runs.first.text, 'hola');
    expect(b.body.paras[0].runs.first.style.size, 24);
    expect(b.body.paras[0].runs.last.style.size, isNull);
    expect(textRect(b, line).height, closeTo(2 * line, 1), reason: 'con 24 pt el bloque ocupa 2 renglones');

    // A+ sube al siguiente de la lista y A- baja
    be.fields[0].ctl.selection = const TextSelection(baseOffset: 1, extentOffset: 5);
    await t.pump();
    await t.tap(find.byKey(const Key('fmt-size-up')));
    await settle(t, 300);
    expect(b.body.paras[0].runs.first.style.size, 28);
    await t.tap(find.byKey(const Key('fmt-size-down')));
    await settle(t, 300);
    expect(b.body.paras[0].runs.first.style.size, 24);
    expect(textRect(b, line).height, closeTo(2 * line, 1));

    // volver y entrar: el tamaño quedó guardado
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1500);
    final nb = await savedNotebook('Tamaño');
    final s = Storage(root: root);
    await s.init();
    final saved = (await s.loadNotebook(nb)).texts.values.single;
    expect(saved.body.paras[0].runs.first.style.size, 24);
    expect(saved.body.paras[0].runs.last.style.size, isNull);
  });

  testWidgets('texto: selección que cruza párrafos (arrastrar), negrita y borrar', (t) async {
    await start(t);
    await createNotebook(t, 'Cruce');
    await t.tap(find.byTooltip('Texto con teclado'));
    await settle(t, 600);
    final ed = editor(t);
    final b = ed.doc.texts.values.single;
    final be = ed.texts.editor(b.id)!;
    await t.enterText(find.byKey(Key('para-${b.id}-0')), 'uno');
    await settle(t, 300);
    await t.enterText(find.byKey(Key('para-${b.id}-0')), 'uno\n');
    await settle(t, 300);
    await t.enterText(find.byKey(Key('para-${b.id}-1')), 'dos');
    await settle(t, 300);
    expect(b.body.paras.length, 2);

    // mantener apretado en el primer párrafo y arrastrar hasta el segundo
    final r0 = t.getRect(find.byKey(Key('para-${b.id}-0')));
    final r1 = t.getRect(find.byKey(Key('para-${b.id}-1')));
    final g = await t.startGesture(Offset(r0.left + 2, r0.center.dy));
    await t.pump(const Duration(milliseconds: 400));
    await g.moveTo(Offset(r1.left + 30, r1.center.dy));
    await t.pump();
    await g.up();
    await settle(t, 300);
    expect(be.across, isNotNull, reason: 'la selección cruzó de un párrafo al otro');
    await t.tap(find.byKey(const Key('fmt-bold')));
    await settle(t, 300);
    expect(b.body.paras[0].runs.first.style.bold, isTrue);
    expect(b.body.paras[1].runs.first.style.bold, isTrue);

    await t.tap(find.byKey(const Key('across-delete')));
    await settle(t, 300);
    expect(b.body.paras.length, 1, reason: 'borrar une los párrafos de las puntas');
    expect(be.across, isNull);
  });

  testWidgets('insertar imagen (selector simulado) mantiene la proporción', (t) async {
    final img = await fakeImage(400, 300);
    Pickers.image = (_) async => img;
    await start(t);
    await createNotebook(t, 'Imágenes');
    await t.tap(find.byKey(const Key('insert')));
    await settle(t);
    await t.tap(find.text('Imagen'));
    await settle(t, 1200);
    final it = editor(t).doc.items.values.single;
    expect(it.type, 'image');
    expect(it.h / it.w, closeTo(.75, .01));
    expect(
      await File('${root.path}/media/${it.file}').exists(),
      isTrue,
      reason: 'la imagen se copió a la carpeta del cuaderno',
    );
  });

  testWidgets('texto con teclado: seleccionar, escalar y rotar como una entidad, deshacer (issue #12)', (t) async {
    await start(t);
    await createNotebook(t, 'Texto libre');
    await t.tap(find.byTooltip('Texto con teclado'));
    await settle(t, 600);
    final ed = editor(t);
    final b0 = ed.doc.texts.values.single;
    await t.enterText(find.byKey(Key('para-${b0.id}-0')), 'texto libre');
    await settle(t, 400);
    await t.tap(find.byTooltip('Seleccionar'));
    await settle(t);
    final p = docToScreen(t);
    final r = textRect(b0, ed.doc.lineAt(b0.y));
    // ventana alrededor del texto
    await stylusDrag(t, p(r.topLeft - const Offset(25, 25)), p(r.bottomRight + const Offset(25, 25)));
    expect(ed.sel.texts, {b0.id});
    expect(
      find.byKey(const Key('selHandle-rotate')),
      findsOneWidget,
      reason: 'la manija de rotar también con solo texto',
    );
    final x0 = b0.x, y0 = b0.y;

    // escalar con la esquina de abajo a la derecha
    final tl = t.getCenter(find.byKey(const Key('selHandle-tl'))),
        br = t.getCenter(find.byKey(const Key('selHandle-br')));
    await stylusDrag(t, br, tl + (br - tl) * 1.5);
    var tx = ed.doc.texts.values.single;
    expect(tx.scale, closeTo(1.5, .15));
    expect(tx.transformed, isTrue);

    // rotar ~90° con la manija de arriba
    final rot = t.getCenter(find.byKey(const Key('selHandle-rotate')));
    final c =
        (t.getCenter(find.byKey(const Key('selHandle-tl'))) + t.getCenter(find.byKey(const Key('selHandle-br')))) / 2;
    await stylusDrag(t, rot, c + Offset((rot - c).distance, 0));
    tx = ed.doc.texts.values.single;
    expect(tx.angle, closeTo(pi / 2, .2));
    expect(find.text('Enderezar'), findsOneWidget);

    // se guarda con su escala y giro
    await settle(t, 1200);
    final nb = await savedNotebook('Texto libre');
    final st = Storage(root: root);
    await st.init();
    final saved = (await st.loadNotebook(nb)).texts.values.single;
    expect(saved.scale, closeTo(tx.scale, 1e-9));
    expect(saved.angle, closeTo(tx.angle, 1e-9));

    // deshacer: el giro y después la escala; vuelve a su lugar
    await t.tap(find.byTooltip('Deshacer'));
    await settle(t);
    expect(ed.doc.texts.values.single.angle, 0);
    await t.tap(find.byTooltip('Deshacer'));
    await settle(t);
    tx = ed.doc.texts.values.single;
    expect(tx.scale, 1);
    expect(tx.x, closeTo(x0, .01));
    expect(tx.y, closeTo(y0, .01));
  });
}
