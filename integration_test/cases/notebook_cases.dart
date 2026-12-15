// Casos de integración: notebook. Los registra app_test.dart (un solo arranque de la app para todos).

import 'dart:io';

import 'package:apuntes/app/app.dart';
import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/data/storage.dart';
import 'package:apuntes/features/editor/page_editor/page_editor.dart';
import 'package:apuntes/features/editor/page_editor/viewport.dart' show kTopPad;
import 'package:apuntes/io/export.dart';
import 'package:apuntes/io/media_import.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:material_ui/material_ui.dart';

import '../helpers.dart';
import '../tablet_sim.dart';

/// Registra los casos de notebook.
void notebookTests() {
  testWidgets('cuaderno: se renombra desde adentro, tocando el título y desde el menú ⋮, y la biblioteca lo muestra', (
    t,
  ) async {
    await start(t);
    await createNotebook(t, 'Original');
    expect((t.widget(find.byKey(const Key('nbTitle'))) as Text).data, 'Original');

    // tocando el título
    await tapV(t, find.byKey(const Key('nbTitleTap')));
    await settle(t);
    await t.enterText(find.byKey(const Key('askText')), 'Desde el título');
    await t.tap(find.byKey(const Key('askOk')));
    await settle(t, 600);
    expect((t.widget(find.byKey(const Key('nbTitle'))) as Text).data, 'Desde el título');

    // desde el menú ⋮
    await tapMoreIcon(t, 'rename');
    await t.enterText(find.byKey(const Key('askText')), 'Desde el menú');
    await t.tap(find.byKey(const Key('askOk')));
    await settle(t, 600);
    expect((t.widget(find.byKey(const Key('nbTitle'))) as Text).data, 'Desde el menú');

    // volver: la biblioteca ya muestra el nombre nuevo
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
    expect(find.byKey(const Key('nb-Desde el menú')), findsOneWidget);
    expect(find.byKey(const Key('nb-Original')), findsNothing);
  });

  testWidgets('modo lectura: el lápiz no dibuja', (t) async {
    await start(t);
    await createNotebook(t, 'Lectura');
    await t.tap(find.byKey(const Key('reading')));
    await settle(t);
    final c = sheetCenter(t);
    await stylusLine(t, c, c + const Offset(150, 0));
    expect(editor(t).doc.strokes, isEmpty);
    await t.tap(find.byKey(const Key('reading')));
    await settle(t);
    await stylusLine(t, c, c + const Offset(150, 0));
    expect(editor(t).doc.strokes.length, 1);
    // salir: que el guardado termine antes de que el test borre su carpeta
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
  });

  testWidgets('panel de páginas: contador, agregar hoja y marcador', (t) async {
    await start(t);
    await createNotebook(t, 'Panel');
    await t.tap(find.byKey(const Key('pagesBtn')));
    await settle(t, 600);
    expect(find.byKey(const Key('pagesPanel')), findsOneWidget);
    expect(find.byKey(const Key('thumb-1')), findsOneWidget);

    await t.tap(find.byKey(const Key('addPage')));
    await settle(t, 800);
    expect(find.byKey(const Key('thumb-2')), findsOneWidget);
    final counter = t.widget<Text>(find.byKey(const Key('pageCounter')));
    expect(counter.textSpan!.toPlainText(), '2 / 2');

    // volver a la primera tocando su miniatura
    await t.tap(find.byKey(const Key('thumb-1')));
    await settle(t, 600);
    expect(t.widget<Text>(find.byKey(const Key('pageCounter'))).textSpan!.toPlainText(), '1 / 2');
    expect(t.widget<Text>(find.byKey(const Key('sheetCounter'))).data, '1 / 2', reason: 'contador del título');

    // marcador
    await t.tap(find.descendant(of: find.byKey(const Key('thumb-2')), matching: find.byType(IconButton)));
    await settle(t, 600);
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
    expect((await savedNotebook('Panel')).sheets[1].bookmark, isTrue);
  });

  testWidgets('secciones: crear una, escribir en ella, volver a la otra (no se ve), cerrar y reabrir el cuaderno', (
    t,
  ) async {
    await start(t);
    await createNotebook(t, 'Secciones');
    await t.tap(find.byKey(const Key('pagesBtn')));
    await settle(t, 600);

    // el botón siempre está y muestra la sección activa
    expect((t.widget(find.byKey(const Key('sectionName'))) as Text).data, 'General');
    final c = sheetCenter(t);
    await stylusLine(t, c, c + const Offset(200, 40));
    expect(editor(t).doc.strokes.length, 1);

    // nueva sección "Práctica": se abre con una hoja en blanco (no se ve lo de General)
    await t.tap(find.byKey(const Key('sectionsButton')));
    await settle(t);
    await t.tap(find.byKey(const Key('newSection')));
    await settle(t);
    await t.enterText(find.byKey(const Key('askText')), 'Práctica');
    await t.tap(find.byKey(const Key('askOk')));
    await settle(t, 2000);
    expect((t.widget(find.byKey(const Key('sectionName'))) as Text).data, 'Práctica');
    expect(editor(t).doc.sheetCount, 1);
    expect(editor(t).doc.strokes, isEmpty);

    // se escribe en ella
    await stylusLine(t, sheetCenter(t), sheetCenter(t) + const Offset(0, 120));
    expect(editor(t).doc.strokes.length, 1);
    final practicaStroke = editor(t).doc.strokes.keys.single;

    // volver a General: está su trazo y no el de Práctica
    await t.tap(find.byKey(const Key('sectionsButton')));
    await settle(t);
    await t.tap(find.byKey(const Key('section-$kGeneralSection')));
    await settle(t, 2000);
    expect((t.widget(find.byKey(const Key('sectionName'))) as Text).data, 'General');
    expect(editor(t).doc.strokes.length, 1);
    expect(editor(t).doc.strokes.containsKey(practicaStroke), isFalse);

    // cerrar y reabrir el cuaderno: todo persiste
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
    final nb = await savedNotebook('Secciones');
    expect(nb.sections.map((s) => s.name), ['General', 'Práctica']);
    expect(nb.totalSheets, 2);
    await t.tap(find.byKey(const Key('nb-Secciones')));
    await settle(t, 1500);
    await t.tap(find.byKey(const Key('pagesBtn')));
    await settle(t, 600);
    expect((t.widget(find.byKey(const Key('sectionName'))) as Text).data, 'General');
    expect(editor(t).doc.strokes.length, 1);
    await t.tap(find.byKey(const Key('sectionsButton')));
    await settle(t);
    await t.tap(find.byKey(Key('section-${nb.sections.last.id}')));
    await settle(t, 2000);
    expect((t.widget(find.byKey(const Key('sectionName'))) as Text).data, 'Práctica');
    expect(editor(t).doc.strokes.keys.single, practicaStroke, reason: 'lo escrito en Práctica sigue ahí');
  });

  testWidgets('el contador del título sigue al scroll', (t) async {
    await start(t);
    await createNotebook(t, 'Scroll');
    // tres hojas más: se agregan desde el panel (cada una después de la actual)
    await t.tap(find.byKey(const Key('pagesBtn')));
    await settle(t, 600);
    for (var i = 0; i < 3; i++) {
      await t.tap(find.byKey(const Key('addPage')));
      await settle(t, 900);
    }
    expect(editor(t).doc.sheetCount, 4);
    await t.tap(find.byKey(const Key('thumb-1')));
    await settle(t, 800);
    expect(t.widget<Text>(find.byKey(const Key('sheetCounter'))).data, '1 / 4');
    // scrollear con el dedo hasta la hoja 3
    final ed = editor(t);
    ed.scroll.jumpTo(2 * kSheetStep * ed.scale);
    await settle(t, 600);
    expect(t.widget<Text>(find.byKey(const Key('sheetCounter'))).data, '3 / 4');
    expect(t.widget<Text>(find.byKey(const Key('pageCounter'))).textSpan!.toPlainText(), '3 / 4');
  });

  testWidgets('agregar, mover y borrar hojas desde el panel', (t) async {
    await start(t);
    await createNotebook(t, 'Hojas');
    // un trazo en la hoja 1 para reconocerla después
    final c = sheetCenter(t);
    await stylusLine(t, c, c + const Offset(200, 0));
    final strokeId = editor(t).doc.strokes.keys.single;

    await t.tap(find.byKey(const Key('pagesBtn')));
    await settle(t, 600);
    await t.tap(find.byKey(const Key('addPage')));
    await settle(t, 900);
    await t.tap(find.byKey(const Key('addPage')));
    await settle(t, 900);
    expect(editor(t).doc.sheetCount, 3);
    expect(find.byKey(const Key('thumb-3')), findsOneWidget);
    expect(t.widget<Text>(find.byKey(const Key('pageCounter'))).textSpan!.toPlainText(), '3 / 3');

    // mover la hoja 1 (con el trazo) después de la 2: el trazo baja una hoja
    Future<void> longPressThumb(int n, String item) async {
      await holdOn(t, find.byKey(Key('thumb-$n')));
      await settle(t, 500);
      await t.tap(find.text(item));
      await settle(t, 900);
    }

    await longPressThumb(1, 'Mover después');
    expect(editor(t).doc.strokes[strokeId]!.bounds.top, greaterThan(kSheetStep), reason: 'el trazo viajó con su hoja');
    expect(editor(t).doc.sheetOfY(editor(t).doc.strokes[strokeId]!.bounds.top), 1);

    // borrar la hoja 2 (la del trazo): pide confirmación y se va con su contenido
    await longPressThumb(2, 'Borrar');
    await t.tap(find.byKey(const Key('confirmDelete')));
    await settle(t, 900);
    expect(editor(t).doc.sheetCount, 2);
    expect(editor(t).doc.strokes, isEmpty);
    expect(find.byKey(const Key('thumb-3')), findsNothing);

    // borrar también la última de las dos; con una sola hoja el menú ya no ofrece "Borrar"
    await longPressThumb(2, 'Borrar');
    await t.tap(find.byKey(const Key('confirmDelete')));
    await settle(t, 900);
    await holdOn(t, find.byKey(const Key('thumb-1')));
    await settle(t, 500);
    expect(find.text('Borrar'), findsNothing, reason: 'con una sola hoja no hay "Borrar"');
    await t.tapAt(const Offset(5, 5)); // cierra el menú
    await settle(t, 400);
    expect(editor(t).doc.sheetCount, 1);

    // todo quedó guardado: una hoja en notebook.json y un solo .sheet
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
    final nb = await savedNotebook('Hojas');
    expect(nb.sheets.length, 1);
    final sheets = Directory('${root.path}/notebooks/${nb.id}/sheets')
        .listSync()
        .where((e) => e.path.endsWith('.sheet'));
    expect(sheets.length, 1);
  });

  testWidgets('hojas: borrar y deshacer, mover con el asa y deshacer, exportar e importar .vynote', (t) async {
    await start(t);
    await createNotebook(t, 'Tres');
    await t.tap(find.byKey(const Key('pagesBtn')));
    await settle(t, 600);
    await t.tap(find.byKey(const Key('addPage')));
    await settle(t, 900);
    await t.tap(find.byKey(const Key('addPage')));
    await settle(t, 900);
    expect(editor(t).doc.sheetCount, 3);
    await t.tap(find.byKey(const Key('pagesBtn'))); // cierra el panel
    await settle(t, 600);

    // un trazo por hoja: se reconocen por la hoja donde caen
    final ed = editor(t);
    for (var k = 0; k < 3; k++) {
      final st = Stroke('st$k', 'pen', '#22211e', 2.6, [100, k * kSheetStep + 200, .5, 500, k * kSheetStep + 200, .5]);
      ed.doc.strokes[st.id] = st;
      ed.doc.markDirtyElement(st);
    }
    // ignore: invalid_use_of_protected_member
    ed.setState(() {});
    await settle(t, 600);
    int sheetOf(String id) => editor(t).doc.sheetOfY(editor(t).doc.strokes[id]!.bounds.top);
    expect([sheetOf('st0'), sheetOf('st1'), sheetOf('st2')], [0, 1, 2]);

    // borrar la hoja 2 y deshacer: vuelve con su trazo
    await t.tap(find.byKey(const Key('pagesBtn')));
    await settle(t, 600);
    await holdOn(t, find.byKey(const Key('thumb-2')));
    await settle(t, 500);
    await t.tap(find.text('Borrar'));
    await settle(t, 500);
    await t.tap(find.byKey(const Key('confirmDelete')));
    await settle(t, 900);
    expect(editor(t).doc.sheetCount, 2);
    expect(editor(t).doc.strokes.containsKey('st1'), isFalse);
    await t.tap(find.byTooltip('Deshacer'));
    await settle(t, 900);
    expect(editor(t).doc.sheetCount, 3);
    expect(editor(t).doc.strokes.containsKey('st1'), isTrue, reason: 'volvió con su trazo');
    expect(sheetOf('st1'), 1);

    // mover la 3 antes de la 1 con el asa, y deshacer
    final from = t.getCenter(find.byKey(const Key('thumbHandle-3')));
    final to = t.getCenter(find.byKey(const Key('thumbDrop-1')));
    final g = await t.startGesture(from);
    await t.pump(const Duration(milliseconds: 50));
    for (var i = 1; i <= 8; i++) {
      await g.moveTo(Offset.lerp(from, to, i / 8)!);
      await t.pump(const Duration(milliseconds: 30));
    }
    await g.up();
    await settle(t, 900);
    expect(sheetOf('st2'), 0, reason: 'la hoja 3 quedó primera');
    await t.tap(find.byTooltip('Deshacer'));
    await settle(t, 900);
    expect(sheetOf('st2'), 2);
    expect(sheetOf('st0'), 0);

    // exportar .vynote (el diálogo del sistema se reemplaza) e importarlo
    await t.tap(find.byKey(const Key('pagesBtn')));
    await settle(t, 600);
    Uint8List? saved;
    final savedSave = saveVynote, savedPick = Pickers.importFile;
    saveVynote = (bytes, name, {required texts}) async {
      saved = bytes;
      return true;
    };
    addTearDown(() {
      saveVynote = savedSave;
      Pickers.importFile = savedPick;
    });
    await openMore(t, 'Exportar');
    await t.tap(find.byKey(const Key('export-vynote')));
    await settle(t, 600);
    expect(saved, isNotNull);
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
    Pickers.importFile = () async => (saved!, 'Tres.vynote');
    await t.tap(find.byKey(const Key('new')));
    await settle(t, 600);
    await t.tap(find.byKey(const Key('importNotebook')));
    await settle(t, 2000);
    final store = Storage(root: root);
    await store.init();
    final idx = await store.loadIndex();
    // al arrancar la app crea "Mi cuaderno": se comparan solo el original y el importado
    final names = idx.notebooks.map((n) => n.name).toList();
    final orig = idx.notebooks.firstWhere((n) => n.name == 'Tres');
    final imp = idx.notebooks.where((n) => n.name == 'Tres (importado)').toList();
    expect(imp.length, 1, reason: 'cuadernos: $names');
    expect(imp.single.id, isNot(orig.id));
    final impDoc = await store.loadNotebook(imp.single);
    expect(impDoc.sheetCount, 3, reason: 'el importado trae sus 3 hojas');
    expect(impDoc.strokes.length, 3, reason: 'y un trazo en cada una');
  });

  testWidgets('borrar el cuaderno desde ⋮ vuelve a la biblioteca', (t) async {
    await start(t);
    await createNotebook(t, 'Descartable');
    await tapMoreIcon(t, 'delete');
    await t.tap(find.byKey(const Key('confirmDelete')));
    await settle(t, 1200);
    expect(find.text('Cuadernos'), findsOneWidget);
    expect(find.byKey(const Key('nb-Descartable')), findsNothing);
  });

  testWidgets('marcadores: marcar la hoja que se ve con nombre, lista en el panel y volver a ella (issue #35)', (
    t,
  ) async {
    await start(t);
    await createNotebook(t, 'Marcadores');
    await t.tap(find.byKey(const Key('insert')));
    await settle(t);
    await t.tap(find.text('Hoja nueva'));
    await settle(t, 800);
    expect(find.text('2 / 2'), findsOneWidget);
    await t.tap(find.byKey(const Key('bookmarkSheet')));
    await settle(t);
    await t.enterText(find.byKey(const Key('bookmarkName')), 'Parcial');
    await t.tap(find.byKey(const Key('bookmarkSave')));
    await settle(t, 800);
    final d = editor(t).doc;
    expect([d.sheets[1].bookmark, d.sheets[1].title], [true, 'Parcial']);
    final id = d.sheets[1].id;
    await t.tap(find.byKey(const Key('pagesBtn')));
    await settle(t, 600);
    await t.tap(find.byTooltip('Solo marcadas'));
    await settle(t);
    expect(find.descendant(of: find.byKey(Key('bookmarkItem-$id')), matching: find.text('Parcial')), findsOneWidget);
    // a la hoja 1 (sin filtro) y de vuelta con el ítem de la lista
    await t.tap(find.byTooltip('Ver todas'));
    await settle(t);
    await t.tap(find.byKey(const Key('thumb-1')));
    await settle(t, 800);
    expect(editor(t).visibleSheet, 0);
    await t.tap(find.byTooltip('Solo marcadas'));
    await settle(t);
    await t.tap(find.byKey(Key('bookmarkItem-$id')));
    await settle(t, 800);
    expect(editor(t).visibleSheet, 1);
    expect(
      t.widget<Text>(find.byKey(const Key('sheetCounter'))).data,
      '2 / 2',
      reason: 'la barra muestra solo la hoja actual y el total, sin el título',
    );
    // desmarcar con el botón de arriba
    await t.tap(find.byKey(const Key('bookmarkSheet')));
    await settle(t, 600);
    expect(editor(t).doc.sheets[1].bookmark, isFalse);
    expect(find.byKey(Key('bookmarkItem-$id')), findsNothing);
    expect(find.byKey(const Key('noBookmarks')), findsOneWidget);
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
  });

  testWidgets('lienzo infinito: crece a la derecha y hacia abajo, sin botón de hojas, y se conserva (issue #36)', (
    t,
  ) async {
    await start(t);
    await createKindNotebook(t, 'Mapa', canvas: true);
    expect(find.byKey(const Key('pagesBtn')), findsNothing);
    final ed = editor(t);
    expect(ed.doc.nb.canvas, isTrue);
    expect(ed.doc.nb.canvasW, 2000);
    final antes = ed.hscroll.position.maxScrollExtent;
    expect(antes, greaterThan(0), reason: 'el lienzo es más ancho que la pantalla');

    // derecha: se va al borde y se escribe pegado a él
    ed.hscroll.jumpTo(ed.hscroll.position.maxScrollExtent);
    await settle(t, 300);
    final box = t.getRect(find.byType(PageEditor));
    final y = box.top + 300;
    await stylusDrag(t, Offset(box.right - 120, y), Offset(box.right - 40, y + 30));
    expect(ed.doc.strokes.length, 1);
    expect(ed.doc.nb.canvasW, greaterThan(2000));
    expect(ed.hscroll.position.maxScrollExtent, greaterThan(antes), reason: 'se puede scrollear más a la derecha');

    // abajo: se va al final y se escribe cerca del borde de abajo
    ed.scroll.jumpTo(ed.scroll.position.maxScrollExtent);
    await settle(t, 300);
    final sheets = ed.doc.sheetCount;
    await stylusDrag(t, Offset(box.left + 300, box.bottom - 80), Offset(box.left + 400, box.bottom - 60));
    expect(ed.doc.sheetCount, greaterThan(sheets));

    final w = ed.doc.nb.canvasW;
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
    final nb = await savedNotebook('Mapa');
    expect(nb.canvas, isTrue);
    expect(nb.canvasW, w);
    await t.tap(find.byKey(const Key('nb-Mapa')));
    await settle(t, 1500);
    expect(editor(t).doc.nb.canvasW, w);
    expect(editor(t).doc.strokes.length, 2, reason: 'los trazos quedaron guardados');
    expect(find.byKey(const Key('pagesBtn')), findsNothing);
  });

  testWidgets('cuaderno de hojas con el tipo por defecto: sigue igual (issue #36)', (t) async {
    await start(t);
    await createKindNotebook(t, 'Hojas', canvas: false);
    expect(find.byKey(const Key('pagesBtn')), findsOneWidget);
    expect(editor(t).doc.nb.canvas, isFalse);
    expect(editor(t).doc.width, kW);
  });

  testWidgets('índice: al cerrarlo la vista se queda en el título elegido', (t) async {
    // 1200 x 800 lógicos, sea cual sea la densidad: la escala depende del ancho (hasta 1100 de hoja) y el panel del
    // índice se come parte; más ancho que esto, con el panel abierto la hoja seguiría en su tope y no cambiaría nada
    sim(t); // en la PC: densidad y barra de la tablet; el tamaño es el de acá abajo
    t.view.physicalSize = const Size(1200, 800) * t.view.devicePixelRatio;
    addTearDown(t.view.resetPhysicalSize);
    await t.pumpWidget(VynoteApp(root: root));
    await settle(t, 1500);
    await createNotebook(t, 'IndiceSalto');
    final ed = editor(t);
    while (ed.doc.sheetCount < 8) {
      ed.doc.addSheet();
    }
    ed.sheetsChanged();
    await settle(t, 600);
    final head = Heading(newId('h'), level: 1, title: 'Capítulo cinco', y: 400);
    ed.doc.sheets[5].heads.add(head);
    ed.headingsChanged();
    await settle(t);

    double docY() => (ed.scroll.offset - kTopPad) / ed.scale;
    final scale0 = ed.scale;

    // abrir el índice y tocar el título
    await t.tap(find.byKey(const Key('indexBtn')));
    await settle(t, 800);
    expect(
      ed.scale,
      isNot(closeTo(scale0, 1e-3)),
      reason: 'el panel tiene que cambiar la escala para que valga el caso',
    );
    await t.tap(find.byKey(Key('indexEntry-${head.id}')));
    await settle(t, 800);
    expect(ed.visibleSheet, 5);
    final y0 = docY();

    // cerrarlo: la vista se queda
    await t.tap(find.byKey(const Key('indexBtn')));
    await settle(t, 800);
    expect(ed.visibleSheet, 5);
    expect((docY() - y0).abs(), lessThan(2));

    // abrirlo de nuevo sin tocar nada: sigue ahí
    await t.tap(find.byKey(const Key('indexBtn')));
    await settle(t, 800);
    expect(ed.visibleSheet, 5);
    expect((docY() - y0).abs(), lessThan(2));

    // volver arriba, tocar el título y cerrar enseguida (el scroll animado todavía no terminó)
    ed.scrollToSheet(0, animate: false);
    await settle(t, 400);
    expect(ed.visibleSheet, 0);
    await t.tap(find.byKey(Key('indexEntry-${head.id}')));
    await t.pump(const Duration(milliseconds: 100));
    await t.tap(find.byKey(const Key('indexBtn')));
    await settle(t, 800);
    expect(ed.visibleSheet, 5);
  });

  testWidgets(
    'teléfono vertical: lectura, pantalla completa y marcador pasan al menú ⋮ y los paneles se abren encima',
    (t) async {
      await start(t);
      t.view.physicalSize = const Size(411, 890) * t.view.devicePixelRatio;
      addTearDown(t.view.resetPhysicalSize);
      await settle(t);
      await createNotebook(t, 'Telefono');
      final screen = Offset.zero & (t.view.physicalSize / t.view.devicePixelRatio);
      expect(find.byKey(const Key('reading')), findsNothing);
      expect(find.byKey(const Key('bookmarkSheet')), findsNothing);
      final title = t.getRect(find.byKey(const Key('nbTitle')));
      expect(
        screen.contains(title.topLeft) && screen.contains(title.bottomRight),
        isTrue,
        reason: 'el título se ve ($title)',
      );

      bool readOnly() => t.widget<PageEditor>(find.byType(PageEditor)).readOnly;
      await t.tap(find.byKey(const Key('more')));
      await settle(t);
      await t.tap(find.byKey(const Key('more-reading')));
      await settle(t);
      expect(readOnly(), isTrue);
      await t.tap(find.byKey(const Key('more')));
      await settle(t);
      await t.tap(find.byKey(const Key('more-reading')));
      await settle(t);
      expect(readOnly(), isFalse);

      await t.tap(find.byKey(const Key('more')));
      await settle(t);
      await t.tap(find.byKey(const Key('more-bookmark')));
      await settle(t);
      await t.tap(find.byKey(const Key('bookmarkSave')));
      await settle(t, 800);
      expect(editor(t).doc.sheets[0].bookmark, isTrue);

      await t.tap(find.byKey(const Key('pagesBtn')));
      await settle(t, 800);
      expect(find.byKey(const Key('panelScrim')), findsOneWidget);
      expect((t.getRect(find.byType(PageEditor)).width - screen.width).abs(), lessThanOrEqualTo(1));
      // el panel tapa el centro del fondo: se toca el tramo que sobra a la derecha
      await t.tapAt(Offset(screen.width - 20, screen.height / 2));
      await settle(t, 800);
      expect(find.byKey(const Key('panelScrim')), findsNothing);
      expect(t.takeException(), isNull);
      await t.tap(find.byKey(const Key('back')));
      await settle(t, 1200);
    },
  );
}
