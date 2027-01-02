import 'dart:io';
import 'dart:math';

import 'package:apuntes/app/app.dart';
import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/data/storage.dart';
import 'package:apuntes/features/editor/page_editor/page_editor.dart';
import 'package:apuntes/features/editor/panels/format_bar.dart';
import 'package:apuntes/features/editor/panels/toolbar.dart';
import 'package:apuntes/features/export/share_desktop.dart';
import 'package:apuntes/features/notebook/desktop/molecules/section_tabs.dart';
import 'package:apuntes/features/notebook/desktop/organisms/status_bar.dart';
import 'package:apuntes/features/notebook/desktop/organisms/tool_panel.dart';
import 'package:apuntes/features/notebook/notebook_screen.dart';
import 'package:apuntes/features/notebook/notebook_top_bar.dart';
import 'package:apuntes/io/vynote_file.dart';
import 'package:apuntes/rendering/text_flow.dart';
import 'package:apuntes/rendering/text_layout.dart';
import 'package:apuntes/sync/sync_controller.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_backend.dart';
import '../helpers/fake_remote_store.dart';
import '../helpers/l10n_app.dart';

/// Sin isolates: Isolate.run no anda dentro del reloj falso de los tests de widgets.
const _opts = StorageOptions(isolates: false);

/// Un controlador de sincronización con el estado que se le pida (sin conectar nada).
class _FakeSync extends SyncController {
  _FakeSync(Storage store, this.fake) : super(store: store, backend: FakeBackend(FakeRemoteStore()));
  SyncStatus fake;
  @override
  SyncStatus get status => fake;
  void set(SyncStatus s) {
    fake = s;
    notifyListeners();
  }
}

/// El cuaderno con la interfaz de escritorio (plataforma linux): menú, cinta, pestañas de sección, panel lateral.
/// Con la plataforma de siempre (android) tiene que verse la interfaz táctil.
void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('apuntes_desktop_ui');
  });
  tearDown(() async {
    await Storage.settleWrites();
    if (await root.exists()) await root.delete(recursive: true);
  });

  Future<void> settle(WidgetTester t, [int ms = 600]) async {
    for (var i = 0; i < ms ~/ 100; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> until(WidgetTester t, bool Function() ok, {int max = 100}) async {
    for (var i = 0; i < max && !ok(); i++) {
      await settle(t, 100);
    }
  }

  Future<void> seed({bool sections = false, bool canvas = false}) async {
    final nb = Notebook.create('Escritorio', canvas: canvas);
    if (sections) nb.addSection('Práctica');
    final d = NotebookDoc(nb);
    final s = Storage(root: root, options: _opts);
    await s.init();
    await s.saveNotebook(d);
    await s.saveIndex(NotesIndex(notebooks: [nb]));
  }

  Future<void> open(WidgetTester t, {bool sections = false, bool canvas = false}) async {
    t.view.physicalSize = const Size(1440, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      if (!d.exceptionAsString().contains('overflowed')) prev?.call(d);
    };
    addTearDown(() => FlutterError.onError = prev);
    await t.runAsync(() => seed(sections: sections, canvas: canvas));
    await t.pumpWidget(VynoteApp(root: root, storageOptions: _opts));
    // la biblioteca de escritorio es una lista: doble clic en la fila abre el cuaderno
    await until(t, () => find.text('Escritorio').evaluate().isNotEmpty);
    await t.tap(find.text('Escritorio'));
    await t.pump(const Duration(milliseconds: 60));
    await t.tap(find.text('Escritorio').first);
    await until(t, () => find.byType(PageEditor).evaluate().isNotEmpty);
    await settle(t, 400);
  }

  PageEditorState editor(WidgetTester t) => t.state<PageEditorState>(find.byType(PageEditor));
  NotebookScreenState screen(WidgetTester t) => t.state<NotebookScreenState>(find.byType(NotebookScreen));

  /// Documento -> pantalla: la capa de la hoja mide exactamente kW * escala y se pregunta al render (cuenta scroll y zoom).
  Offset Function(Offset) docToScreen(WidgetTester t) {
    final ed = editor(t);
    final layers = find
        .descendant(of: find.byType(PageEditor), matching: find.byType(Listener))
        .evaluate()
        .map((e) => e.renderObject as RenderBox)
        .firstWhere((b) => b.hasSize && (b.size.width - kW * ed.scale).abs() < .5);
    return (Offset p) => layers.localToGlobal(p * ed.scale);
  }

  /// Insertar > Nota adhesiva desde el panel (queda en modo "poner": todavía no hay nota). El panel queda en Insertar.
  Future<void> insertStickyMenu(WidgetTester t) async {
    await t.tap(find.byKey(const ValueKey('ribbon-tab-insert')));
    await settle(t, 300);
    await t.ensureVisible(find.byKey(const ValueKey('ribbon-insert-sticky')));
    await settle(t, 200);
    await t.tap(find.byKey(const ValueKey('ribbon-insert-sticky')));
    await settle(t, 400);
  }

  /// Un clic del mouse en el punto [at] de la hoja: pone la nota que esté en modo "poner" (#68).
  Future<void> clickAt(WidgetTester t, Offset at) async {
    await t.tapAt(docToScreen(t)(at), kind: PointerDeviceKind.mouse);
    await settle(t, 400);
  }

  /// Las palabras de todo el texto del cuaderno, hoja por hoja y de arriba abajo (para ver que nada se perdió).
  String flowWords(NotebookDoc d) {
    final blocks = d.texts.values.where((b) => !b.body.isBlank).toList()
      ..sort((a, b) => a.y != b.y ? a.y.compareTo(b.y) : a.x.compareTo(b.x));
    return blocks.map((b) => b.text).join(' ').split(RegExp(r'\s+')).where((w) => w.isNotEmpty).join(' ');
  }

  Iterable<Item> stickies(WidgetTester t) => editor(t).doc.items.values.where((i) => i.type == 'sticky');

  /// Abre la pestaña [name] (insert, home, draw, page) del panel de herramientas.
  Future<void> toolTab(WidgetTester t, String name) async {
    await t.tap(find.byKey(ValueKey('ribbon-tab-$name')));
    await settle(t, 300);
  }

  /// Toca un control del panel (que puede estar más abajo de lo visible).
  Future<void> tapPanel(WidgetTester t, String key) async {
    await t.ensureVisible(find.byKey(ValueKey(key)));
    await t.pump();
    await t.tap(find.byKey(ValueKey(key)));
    await settle(t, 300);
  }

  Future<void> rightClick(WidgetTester t, Finder f) async {
    await t.tap(f, buttons: kSecondaryButton, kind: PointerDeviceKind.mouse);
    await settle(t, 400);
  }

  /// Cada test de escritorio simula la plataforma linux y la deja como estaba al terminar.
  void desk(String name, Future<void> Function(WidgetTester t) body) {
    testWidgets(name, (t) async {
      debugDefaultTargetPlatformOverride = TargetPlatform.linux;
      try {
        await body(t);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  desk('al abrir un cuaderno la herramienta es Texto y no hay barra de herramientas del editor', (t) async {
    await open(t);
    expect(editor(t).tools.tool, Tool.text);
    expect(find.byType(EditorToolbar), findsNothing);
    expect(find.byType(NotebookTopBar), findsNothing);
    expect(editor(t).doc.texts, isEmpty); // no se crea un bloque al abrir
  });

  desk('el panel tiene 4 pestañas, arranca en Texto y sus herramientas cambian la herramienta', (t) async {
    await open(t);
    expect(find.byType(ToolPanel), findsOneWidget);
    for (final n in ['insert', 'home', 'draw', 'page']) {
      expect(find.byKey(ValueKey('ribbon-tab-$n')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('ribbon-text')), findsOneWidget);
    expect(find.byKey(const ValueKey('ribbon-paint')), findsNothing);
    await toolTab(t, 'draw');
    for (final n in ['select', 'pen', 'hl', 'eraser', 'shape', 'paint', 'laser']) {
      expect(find.byKey(ValueKey('ribbon-$n')), findsOneWidget);
    }
    await tapPanel(t, 'ribbon-pen');
    expect(editor(t).tools.tool, Tool.pen);
    expect(find.byKey(const Key('deskWidth')), findsOneWidget);
    await t.drag(find.byKey(const Key('deskWidth')), const Offset(60, 0));
    await settle(t, 300);
    expect(editor(t).tools.current.width, greaterThan(3));
    await settle(t, 1000);
  });

  desk('elegir una herramienta con el teclado pasa a su pestaña', (t) async {
    await open(t);
    await t.sendKeyEvent(LogicalKeyboardKey.keyP);
    await settle(t, 300);
    expect(find.byKey(const ValueKey('ribbon-laser')), findsOneWidget);
    await toolTab(t, 'insert');
    await t.sendKeyEvent(LogicalKeyboardKey.keyP); // ya estaba elegido: igual vuelve a Dibujar
    await settle(t, 300);
    expect(find.byKey(const ValueKey('ribbon-laser')), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.keyT);
    await settle(t, 300);
    expect(find.byKey(const ValueKey('ribbon-fmt-bold')), findsOneWidget);
    await settle(t, 1000);
  });

  desk('(10) la goma: en Dibujar, la tecla E, los tamaños y su panel', (t) async {
    await open(t);
    await toolTab(t, 'draw');
    await tapPanel(t, 'ribbon-eraser');
    expect(editor(t).tools.tool, Tool.eraser);
    await tapPanel(t, 'ribbon-pen');
    expect(editor(t).tools.tool, Tool.pen);
    await t.sendKeyEvent(LogicalKeyboardKey.keyE);
    await settle(t, 200);
    expect(editor(t).tools.tool, Tool.eraser);
    await tapPanel(t, 'deskEraser-1');
    expect(editor(t).tools.eraserSize, 1);
    await tapPanel(t, 'penWidth');
    expect(find.byKey(const ValueKey('eraserSize-2')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('eraserSize-2')));
    await settle(t, 200);
    expect(editor(t).tools.eraserSize, 2);
    await settle(t, 1000);
  });

  desk('un favorito se borra con clic derecho', (t) async {
    await open(t);
    await toolTab(t, 'draw');
    await tapPanel(t, 'ribbon-pen');
    final n = editor(t).tools.favorites.length;
    await rightClick(t, find.byKey(const ValueKey('fav-1')));
    await t.tap(find.byKey(const ValueKey('panelFavDelete')));
    await settle(t, 300);
    expect(editor(t).tools.favorites, hasLength(n - 1));
    await settle(t, 1000);
  });

  desk('la barra de arriba solo tiene Archivo y Ayuda; lo demás está en el panel', (t) async {
    await open(t);
    for (final m in ['file', 'help']) {
      expect(find.byKey(ValueKey('menu-$m')), findsOneWidget);
    }
    for (final m in ['edit', 'view', 'insert', 'page']) {
      expect(find.byKey(ValueKey('menu-$m')), findsNothing);
    }
    for (final k in ['menu-undo', 'menu-redo', 'menu-paste']) {
      expect(find.byKey(ValueKey(k)), findsOneWidget);
    }
    await toolTab(t, 'page');
    for (final k in ['menu-side', 'menu-find', 'ribbon-style', 'menu-bookmark', 'ribbon-sections', 'menu-reading', 'menu-fullscreen', 'menu-zoomlock']) {
      expect(find.byKey(ValueKey(k)), findsOneWidget, reason: k);
    }
    // zoom y bloqueo
    final z = editor(t).tools.zoom;
    await tapPanel(t, 'menu-zoomlock');
    expect(editor(t).tools.zoomLocked, isTrue);
    await tapPanel(t, 'menu-zoomlock');
    await t.tap(find.byKey(const Key('deskZoomIn')).first);
    await settle(t, 300);
    expect(editor(t).tools.zoom, greaterThan(z));
    expect(editor(t).doc.items.values.where((i) => i.type == 'sticky'), isEmpty);
    await insertStickyMenu(t);
    expect(editor(t).doc.items.values.where((i) => i.type == 'sticky'), isEmpty); // todavía hay que hacer clic donde va (#68)
    await clickAt(t, const Offset(400, 350));
    expect(editor(t).doc.items.values.where((i) => i.type == 'sticky'), hasLength(1));
    await settle(t, 1000); // el guardado diferido termina antes de cerrar el test
  });

  desk('(#63) la nota adhesiva se escribe sin hacerle clic', (t) async {
    await open(t);
    await toolTab(t, 'draw');
    await tapPanel(t, 'ribbon-pen');
    await insertStickyMenu(t);
    await clickAt(t, const Offset(400, 350));
    final it = editor(t).doc.items.values.singleWhere((i) => i.type == 'sticky');
    // queda con el cursor adentro: lo que se tipea va a la nota
    expect(editor(t).tools.tool, Tool.text);
    expect(editor(t).sel.isEmpty, isTrue);
    expect(t.testTextInput.hasAnyClients, isTrue);
    t.testTextInput.enterText('hola');
    await settle(t, 300);
    expect(it.text, 'hola');
    // Esc la deja elegida; con Seleccionar, un clic adentro vuelve a escribir en ella
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t, 300);
    expect(editor(t).sel.items, {it.id});
    editor(t).tapTool(Tool.select);
    await settle(t, 200);
    editor(t).sel.replace(items: [it.id]);
    await settle(t, 200);
    await t.tapAt(t.getCenter(find.byKey(ValueKey('sticky-${it.id}'))), kind: PointerDeviceKind.mouse);
    await settle(t, 400);
    expect(editor(t).tools.tool, Tool.text);
    t.testTextInput.enterText('hola chau');
    await settle(t, 300);
    expect(it.text, 'hola chau');
    await settle(t, 1000);
  });

  desk('(#62) las notas adhesivas se borran con el teclado', (t) async {
    await open(t);
    Future<Item> addSticky() async {
      await insertStickyMenu(t);
      await clickAt(t, const Offset(400, 350));
      return editor(t).doc.items.values.where((i) => i.type == 'sticky').last;
    }

    // clic en el borde de la nota (no en su texto): queda seleccionada y Supr la borra
    final a = await addSticky();
    final box = t.getRect(find.byKey(ValueKey('sticky-${a.id}')));
    await t.tapAt(box.topLeft + const Offset(4, -6), kind: PointerDeviceKind.mouse);
    await settle(t, 300);
    expect(editor(t).sel.items, {a.id});
    await t.sendKeyEvent(LogicalKeyboardKey.delete);
    await settle(t, 300);
    expect(editor(t).doc.items.containsKey(a.id), isFalse);
    // deshacer la trae de vuelta
    editor(t).undo();
    await settle(t, 300);
    expect(editor(t).doc.items.containsKey(a.id), isTrue);
    editor(t).redo();
    await settle(t, 300);

    // escribiendo en la nota, Retroceso borra letras (no la nota); Esc la suelta y la deja seleccionada
    final b = await addSticky();
    await t.tap(find.byKey(ValueKey('sticky-${b.id}')), kind: PointerDeviceKind.mouse);
    await settle(t, 300);
    await t.enterText(find.descendant(of: find.byKey(ValueKey('sticky-${b.id}')), matching: find.byType(TextField)), 'ab');
    await settle(t, 300);
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    await settle(t, 300);
    expect(editor(t).doc.items.containsKey(b.id), isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t, 300);
    expect(editor(t).sel.items, {b.id});
    await t.sendKeyEvent(LogicalKeyboardKey.backspace);
    await settle(t, 300);
    expect(editor(t).doc.items.containsKey(b.id), isFalse);
    await settle(t, 1000);
  });

  desk('(#68) Insertar > Nota adhesiva: la nota sigue al mouse y un clic la pone ahí', (t) async {
    await open(t);
    await insertStickyMenu(t);
    final ed = editor(t);
    expect(stickies(t), isEmpty);
    expect(ed.placing, isTrue);
    expect(find.byKey(const ValueKey('sticky-ghost')), findsNothing); // sin mouse sobre la hoja no hay fantasma
    // el mouse pasa por la hoja: aparece la nota fantasma
    const p = Offset(380, 420);
    final mouse = await t.createGesture(kind: PointerDeviceKind.mouse);
    await mouse.addPointer(location: docToScreen(t)(const Offset(200, 200)));
    await mouse.moveTo(docToScreen(t)(p));
    await t.pump();
    expect(find.byKey(const ValueKey('sticky-ghost')), findsOneWidget);
    // el clic la pone centrada en el punto, lista para escribir, sin crear ningún bloque de texto
    await mouse.down(docToScreen(t)(p));
    await mouse.up();
    await settle(t, 600);
    final it = stickies(t).single;
    expect(ed.placing, isFalse);
    expect(find.byKey(const ValueKey('sticky-ghost')), findsNothing);
    expect((it.rect.center - p).distance, lessThan(2));
    expect(ed.tools.tool, Tool.text);
    expect(t.testTextInput.hasAnyClients, isTrue);
    expect(ed.doc.texts, isEmpty);
    // deshacer la saca
    ed.undo();
    await settle(t, 300);
    expect(stickies(t), isEmpty);
    await settle(t, 1000);
  });

  desk('(#68) Esc sale del modo poner sin insertar nada', (t) async {
    await open(t);
    await insertStickyMenu(t);
    expect(editor(t).placing, isTrue);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t, 300);
    expect(editor(t).placing, isFalse);
    expect(stickies(t), isEmpty);
    await settle(t, 1000);
  });

  for (final tool in [Tool.text, Tool.pen]) {
    desk('(#69) la nota se mueve desde su agarradera con la herramienta ${tool.name}', (t) async {
      await open(t);
      await insertStickyMenu(t);
      await clickAt(t, const Offset(380, 420));
      final ed = editor(t);
      final it = stickies(t).single;
      ed.tapTool(tool);
      await settle(t, 300);
      expect(ed.tools.tool, tool);
      final x0 = it.x, y0 = it.y;
      final grip = t.getRect(find.byKey(ValueKey('sticky-grip-${it.id}')));
      expect(grip.height, closeTo(kStickyGrip * ed.scale, .01));
      // un clic en la agarradera sin mover: queda elegida, la herramienta no cambia y no se entra a escribir
      await t.tapAt(grip.center, kind: PointerDeviceKind.mouse);
      await settle(t, 500);
      expect(ed.sel.items, {it.id});
      expect(ed.tools.tool, tool);
      expect(t.testTextInput.hasAnyClients, isFalse);
      expect(ed.doc.texts, isEmpty);
      expect((it.x - x0).abs() + (it.y - y0).abs(), lessThan(.01));
      // arrastrarla con el mouse la mueve el delta / escala, sin trazos ni textos
      final g = await t.startGesture(grip.center, kind: PointerDeviceKind.mouse);
      for (var i = 1; i <= 8; i++) {
        await g.moveTo(grip.center + Offset(10.0 * i, 6.0 * i));
        await t.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await settle(t, 400);
      expect(it.x - x0, closeTo(80 / ed.scale, 1));
      expect(it.y - y0, closeTo(48 / ed.scale, 1));
      expect(ed.doc.strokes, isEmpty);
      expect(ed.doc.texts, isEmpty);
      expect(ed.tools.tool, tool);
      // deshacer la devuelve
      ed.undo();
      await settle(t, 300);
      expect(ed.doc.items[it.id]!.x, closeTo(x0, .01)); // deshacer pone una copia: se lee de nuevo del documento
      expect(ed.doc.items[it.id]!.y, closeTo(y0, .01));
      await settle(t, 1000);
    });
  }

  desk('(#53) un cuaderno viejo con texto que pasa del final de la hoja lo sigue en la hoja siguiente', (t) async {
    t.view.physicalSize = const Size(1440, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final bytes = File('test/fixtures/issue53_old_text.vynote').readAsBytesSync();
    // el texto plano de todo el cuaderno tal como viene en el archivo, antes de abrirlo
    late Notebook imported;
    var before = '';
    await t.runAsync(() async {
      final store = Storage(root: root, options: _opts);
      await store.init();
      imported = await importNotebookBytes(store, bytes, taken: {});
      await store.saveIndex(NotesIndex(notebooks: [imported]));
      final d = await store.loadNotebook(
        Notebook(imported.id, imported.name)..sheets.addAll(imported.sheets.map((m) => m.copy())),
      );
      before = flowWords(d);
    });
    expect(before, isNotEmpty);
    await t.pumpWidget(VynoteApp(root: root, storageOptions: _opts));
    await until(t, () => find.text(imported.name).evaluate().isNotEmpty);
    await t.tap(find.text(imported.name));
    await t.pump(const Duration(milliseconds: 60));
    await t.tap(find.text(imported.name).first);
    await until(t, () => find.byType(PageEditor).evaluate().isNotEmpty);
    await settle(t, 400);
    final ed = editor(t);
    // se cargan todas las hojas (como al recorrerlas) y se deja que el texto siga solo
    await t.runAsync(() => ed.widget.store.loadSheets(ed.doc, [for (final m in ed.doc.sheets) m.id]));
    await settle(t, 1500);
    final d = ed.doc;
    for (var k = 0; k < d.sheetCount; k++) {
      final limit = k * kSheetStep + kSheetH - bottomMarginUnits(d.sheets[k].size);
      expect(
        d.texts.values.where((b) => !b.body.isBlank && d.sheetOfY(b.y) == k),
        hasLength(lessThanOrEqualTo(1)),
        reason: 'hoja $k: el texto es un solo flujo (sin bloques encimados)',
      );
      for (final tb in d.texts.values) {
        if (d.sheetOfY(tb.y) != k) continue;
        final r = textRect(tb, d.lineAt(tb.y));
        expect(overflowCut(tb, d.lineAt(tb.y), limit - tb.y), isNull, reason: 'hoja $k: el texto pasa del margen de abajo');
        expect(r.bottom, lessThanOrEqualTo(limit + 1), reason: 'hoja $k: el texto termina debajo del margen');
      }
    }
    expect(flowWords(d), before, reason: 'no se perdió ni se movió de lugar ninguna palabra');
    await settle(t, 1000);
  });

  desk('(#53) los títulos del índice siguen exactos cuando el texto pasa a la hoja siguiente', (t) async {
    t.view.physicalSize = const Size(1440, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    late Notebook nb;
    await t.runAsync(() async {
      // cuaderno "viejo": un bloque de 80 renglones que se pasa del final de la hoja 1, y en la hoja 2 un texto que
      // empieza a mitad de hoja (lejos del margen de arriba)
      nb = Notebook.create('Viejo');
      nb.sheets.add(nb.newSheet());
      final d = NotebookDoc(nb);
      final x = flowLeft(nb.sheets[0].size), w = flowWidth(nb.sheets[0].size);
      final a = TextBlock('ta', x, 80, w, [for (var i = 1; i <= 80; i++) 'renglón $i'].join('\n'));
      final b = TextBlock('tb', x, kSheetStep + 720, w, [for (var i = 1; i <= 10; i++) 'B$i'].join('\n'));
      d.texts['ta'] = a;
      d.texts['tb'] = b;
      Heading mark(String id, String title, TextBlock blk, int para, int sheet) {
        final r = layoutBlock(blk, d.lineAt(blk.y)).paras[para];
        return Heading(id, title: title, ids: [blk.id], box: r, y: blk.y + r.top - sheet * kSheetStep);
      }

      nb.sheets[0].heads.add(mark('hA', 'Título A', a, 74, 0));
      nb.sheets[1].heads.add(mark('hB', 'Título B', b, 2, 1));
      final s = Storage(root: root, options: _opts);
      await s.init();
      await s.saveNotebook(d);
      await s.saveIndex(NotesIndex(notebooks: [nb]));
    });
    await t.pumpWidget(VynoteApp(root: root, storageOptions: _opts));
    await until(t, () => find.text('Viejo').evaluate().isNotEmpty);
    await t.tap(find.text('Viejo'));
    await t.pump(const Duration(milliseconds: 60));
    await t.tap(find.text('Viejo').first);
    await until(t, () => find.byType(PageEditor).evaluate().isNotEmpty);
    await settle(t, 400);
    final ed = editor(t);
    await t.runAsync(() => ed.widget.store.loadSheets(ed.doc, [for (final m in ed.doc.sheets) m.id]));
    await settle(t, 1500);
    final d = ed.doc;
    // ya no hay texto debajo del margen de abajo: el reacomodo ocurrió
    expect(d.sheetCount, greaterThan(2));
    final outline = buildOutline(d.nb);
    // el bloque que tiene el texto [txt] y el índice de su párrafo
    (TextBlock, int) where(String txt) {
      for (final b in d.texts.values) {
        final i = b.body.paras.indexWhere((p) => p.text == txt);
        if (i >= 0) return (b, i);
      }
      fail('no está el párrafo $txt');
    }

    final seen = <String, double>{};
    for (final (id, txt) in [('hA', 'renglón 75'), ('hB', 'B3')]) {
      final (blk, para) = where(txt);
      final k = d.sheetOfY(blk.y);
      final r = layoutBlock(blk, d.lineAt(blk.y)).paras[para];
      final want = blk.y + r.top - k * kSheetStep;
      final hs = [
        for (var j = 0; j < d.sheets.length; j++)
          for (final h in d.sheets[j].heads)
            if (h.id == id) (j, h),
      ];
      expect(hs, hasLength(1), reason: '$id está en una sola hoja');
      expect(hs.single.$1, k, reason: '$id está en la hoja donde ahora está "$txt"');
      expect(hs.single.$2.ids, contains(blk.id), reason: '$id apunta al bloque que tiene "$txt"');
      expect(hs.single.$2.y, closeTo(want, .5), reason: '$id: y exacta de "$txt"');
      final e = outline.singleWhere((e) => e.headingId == id);
      expect(e.sheetId, d.sheets[k].id, reason: 'el índice da la hoja de $id');
      expect(e.y, closeTo(want, .5), reason: 'el índice da la y de $id');
      seen[id] = want;
    }
    // tocar "Título B" en el índice lleva a "B3": queda a la vista
    await t.tap(find.byKey(const Key('sideTabIndex')));
    await settle(t, 400);
    await t.tap(find.byKey(const Key('indexEntry-hB')));
    await settle(t, 1200);
    final (blk, para) = where('B3');
    final r = layoutBlock(blk, d.lineAt(blk.y)).paras[para];
    final p = docToScreen(t)(Offset(blk.x, blk.y + r.top));
    final view = t.getRect(find.byType(PageEditor));
    expect(view.contains(p), isTrue, reason: 'el renglón de B3 ($p) se ve en el editor ($view)');
    await settle(t, 1000);
  });

  desk('(#69) lo dibujado encima de la nota se mueve y se borra con ella', (t) async {
    await open(t);
    await insertStickyMenu(t);
    await clickAt(t, const Offset(380, 420));
    final ed = editor(t);
    final it = stickies(t).single;
    ed.tapTool(Tool.pen);
    await settle(t, 300);
    // un trazo con el mouse adentro de la nota
    final c = it.rect.center;
    final g0 = await t.startGesture(docToScreen(t)(c + const Offset(-30, 0)), kind: PointerDeviceKind.mouse);
    for (var i = 1; i <= 6; i++) {
      await g0.moveTo(docToScreen(t)(c + Offset(-30.0 + 10 * i, 5.0 * i)));
      await t.pump(const Duration(milliseconds: 16));
    }
    await g0.up();
    await settle(t, 400);
    expect(ed.doc.strokes, hasLength(1));
    final s = ed.doc.strokes.values.single;
    final sx0 = s.bounds.left, x0 = it.x;
    // la nota se arrastra desde su agarradera 100 px a la derecha: el trazo va con ella
    final grip = t.getRect(find.byKey(ValueKey('sticky-grip-${it.id}')));
    final g = await t.startGesture(grip.center, kind: PointerDeviceKind.mouse);
    for (var i = 1; i <= 10; i++) {
      await g.moveTo(grip.center + Offset(10.0 * i, 0));
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await settle(t, 400);
    expect(it.x - x0, closeTo(100 / ed.scale, 1));
    final moved = ed.doc.strokes.values.single;
    expect(moved.bounds.left - sx0, closeTo(100 / ed.scale, 1));
    // elegida y borrada con Supr: se va el trazo también
    expect(ed.sel.strokes, {moved.id});
    await t.sendKeyEvent(LogicalKeyboardKey.delete);
    await settle(t, 300);
    expect(ed.doc.items, isEmpty);
    expect(ed.doc.strokes, isEmpty);
    // deshacer devuelve los dos
    ed.undo();
    await settle(t, 300);
    expect(ed.doc.items, hasLength(1));
    expect(ed.doc.strokes, hasLength(1));
    await settle(t, 1000);
  });

  desk('(#69) nota elegida con su dibujo: no se ofrece rotar, y dibujar afuera la suelta', (t) async {
    await open(t);
    await insertStickyMenu(t);
    await clickAt(t, const Offset(380, 420));
    final ed = editor(t);
    final it = stickies(t).single;
    ed.tapTool(Tool.pen);
    await settle(t, 300);
    Future<void> line(Offset a) async {
      final g = await t.startGesture(docToScreen(t)(a), kind: PointerDeviceKind.mouse);
      for (var i = 1; i <= 6; i++) {
        await g.moveTo(docToScreen(t)(a + Offset(10.0 * i, 5.0 * i)));
        await t.pump(const Duration(milliseconds: 16));
      }
      await g.up();
      await settle(t, 400);
    }

    await line(it.rect.center + const Offset(-30, 0));
    // se elige desde la agarradera: nota + trazo, sin manija de rotar (giraría solo la tinta)
    final grip = t.getRect(find.byKey(ValueKey('sticky-grip-${it.id}')));
    final g = await t.startGesture(grip.center, kind: PointerDeviceKind.mouse);
    await g.moveTo(grip.center + const Offset(20, 0));
    await t.pump(const Duration(milliseconds: 16));
    await g.up();
    await settle(t, 400);
    expect(ed.sel.items, {it.id});
    expect(ed.sel.strokes, hasLength(1));
    expect(find.byKey(const ValueKey('selHandle-br')), findsOneWidget);
    expect(find.byKey(const ValueKey('selHandle-rotate')), findsNothing);
    // dibujar lejos de la nota la suelta
    await line(Offset(it.rect.left - 150, it.rect.center.dy));
    expect(ed.sel.isEmpty, isTrue);
    expect(ed.doc.strokes, hasLength(2));
    await settle(t, 1000);
  });

  desk('(#69) en modo Texto una imagen elegida con un clic se arrastra con el mouse', (t) async {
    await open(t);
    final ed = editor(t);
    final img = Item('img1', 'image', 300, 300, 200, 120)..z = ed.doc.nextZ();
    ed.doc.items[img.id] = img;
    ed.doc.markDirtyElement(img);
    ed.refresh();
    await settle(t, 300);
    expect(ed.tools.tool, Tool.text);
    // clic en el borde: queda elegida (#62)
    await t.tapAt(docToScreen(t)(Offset(img.x + 100, img.y + 1)), kind: PointerDeviceKind.mouse);
    await settle(t, 400);
    expect(ed.sel.items, {img.id});
    final x0 = img.x, y0 = img.y;
    final a = docToScreen(t)(img.rect.center);
    final g = await t.startGesture(a, kind: PointerDeviceKind.mouse);
    for (var i = 1; i <= 8; i++) {
      await g.moveTo(a + Offset(8.0 * i, 5.0 * i));
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await settle(t, 400);
    expect(img.x - x0, closeTo(64 / ed.scale, 1));
    expect(img.y - y0, closeTo(40 / ed.scale, 1));
    expect(ed.tools.tool, Tool.text);
    expect(ed.doc.texts, isEmpty);
    ed.undo();
    await settle(t, 300);
    expect(ed.doc.items[img.id]!.x, closeTo(x0, .01));
    await settle(t, 1000);
  });

  desk('(#60) Archivo > Compartir: el PDF queda en un archivo y se ofrece correo, carpeta o guardar', (t) async {
    await open(t);
    final dir = await t.runAsync(() => Directory.systemTemp.createTemp('vynote_share'));
    addTearDown(() => dir!.delete(recursive: true));
    final calls = <String>[];
    File? sent;
    final prevEmail = DesktopShare.email, prevFolder = DesktopShare.showInFolder, prevDir = DesktopShare.folder;
    addTearDown(() {
      DesktopShare.email = prevEmail;
      DesktopShare.showInFolder = prevFolder;
      DesktopShare.folder = prevDir;
    });
    DesktopShare.folder = () async => dir!;
    DesktopShare.email = (f, subject) async {
      calls.add('email:$subject');
      sent = f;
      return true;
    };
    DesktopShare.showInFolder = (f) async {
      calls.add('folder');
      sent = f;
      return true;
    };
    Future<void> share() async {
      await t.tap(find.byKey(const ValueKey('menu-file')));
      await settle(t, 300);
      await t.tap(find.byKey(const ValueKey('menu-share')));
      await until(t, () => find.byKey(const Key('shareDialog')).evaluate().isNotEmpty, max: 200);
      await settle(t, 200);
    }

    await share();
    expect(find.byKey(const Key('share-email')), findsOneWidget);
    expect(find.byKey(const Key('share-folder')), findsOneWidget);
    expect(find.byKey(const Key('share-save')), findsOneWidget);
    await t.tap(find.byKey(const Key('share-email')));
    await settle(t, 300);
    expect(calls, ['email:Escritorio']);
    final bytes = await t.runAsync(() => sent!.readAsBytes());
    expect(String.fromCharCodes(bytes!.take(4)), '%PDF');
    expect(sent!.path, endsWith('Escritorio.pdf'));
    await share();
    await t.tap(find.byKey(const Key('share-folder')));
    await settle(t, 300);
    expect(calls.last, 'folder');
    await settle(t, 1000);
  });

  desk('las pestañas de sección: clic en la segunda la activa', (t) async {
    await open(t, sections: true);
    expect(screen(t).nb.activeSection.name, 'General');
    await t.tap(find.descendant(of: find.byType(DesktopSectionTabs), matching: find.text('Práctica')));
    await until(t, () => screen(t).nb.activeSection.name == 'Práctica');
    await settle(t, 600);
    expect(screen(t).nb.activeSection.name, 'Práctica');
  });

  desk('la columna izquierda arranca en Hojas y Ctrl+\\ la oculta', (t) async {
    await open(t);
    expect(find.byKey(const Key('desktopSidePanel')), findsOneWidget);
    expect(find.byKey(const Key('pagesPanel')), findsOneWidget);
    expect(find.byKey(const Key('indexPanel')), findsNothing);
    await t.tap(find.byKey(const Key('sideTabIndex')));
    await settle(t, 400);
    expect(find.byKey(const Key('indexPanel')), findsOneWidget);
    expect(find.byKey(const Key('pagesPanel')), findsNothing);
    await t.tap(find.byKey(const Key('sideTabPages')));
    await settle(t, 400);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.backslash);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settle(t, 400);
    expect(find.byKey(const Key('desktopSidePanel')), findsNothing);
    await t.tap(find.byKey(const Key('deskToggleSide')));
    await settle(t, 400);
    expect(find.byKey(const Key('desktopSidePanel')), findsOneWidget);
    await settle(t, 1000);
  });

  desk('miniaturas: Hoja nueva, marcador desde la miniatura, Marcadas y menú con clic derecho', (t) async {
    await open(t);
    final ed = editor(t);
    await t.tap(find.byKey(const Key('addPage')));
    await settle(t, 600);
    expect(ed.doc.sheetCount, 2);
    final id = ed.doc.sheets[1].id;
    await t.tap(find.byKey(ValueKey('thumbBookmark-$id')));
    await settle(t, 300);
    await t.enterText(find.byKey(const Key('bookmarkName')), 'Repasar');
    await t.tap(find.byKey(const Key('bookmarkSave')));
    await settle(t, 600);
    expect(ed.doc.sheets[1].bookmark, isTrue);
    await t.tap(find.byKey(const Key('deskTabMarked')));
    await settle(t, 400);
    expect(find.byKey(Key('bookmarkItem-$id')), findsOneWidget);
    expect(find.byKey(const Key('thumb-1')), findsNothing);
    expect(find.text('2 · Repasar'), findsOneWidget);
    await t.tap(find.byKey(const Key('sideTabPages')));
    await settle(t, 400);
    await rightClick(t, find.byKey(const Key('thumb-2')));
    expect(find.byKey(const Key('sheetAction-duplicate')), findsOneWidget);
    await t.tap(find.byKey(const Key('sheetAction-delete')));
    await settle(t, 600);
    await t.tap(find.byKey(const Key('confirmDelete')));
    await settle(t, 600);
    expect(ed.doc.sheetCount, 1);
    await settle(t, 1000);
  });

  desk('índice: árbol plegable, menú con clic derecho y resalta lo que se lee; buscar por hoja o título', (t) async {
    await open(t);
    final ed = editor(t);
    await t.tap(find.byKey(const Key('addPage')));
    await settle(t, 600);
    ed.doc.sheets[0].heads.addAll([
      Heading('a', title: 'Óptica', y: 40, ids: ['x']),
      Heading('b', level: 2, title: 'Lentes', y: 120, ids: ['x']),
    ]);
    ed.doc.sheets[1].heads.add(Heading('c', title: 'Ejemplo', y: 40, ids: ['x']));
    ed.headingsChanged();
    await t.tap(find.byKey(const Key('sideTabIndex')));
    await settle(t, 400);
    expect(find.byKey(const Key('indexMindMap')), findsOneWidget);
    await t.tap(find.byKey(const Key('indexToggle-a')));
    await settle(t, 300);
    expect(find.byKey(const Key('indexEntry-b')), findsNothing);
    await t.tap(find.byKey(const Key('indexToggle-a')));
    await settle(t, 300);
    expect(find.byKey(const Key('indexEntry-b')), findsOneWidget);
    Color? colorOf(String text) => t.widget<Text>(
      find.descendant(of: find.byKey(const Key('desktopSidePanel')), matching: find.text(text)),
    ).style?.color;
    await t.tap(find.byKey(const Key('indexEntry-c')));
    await settle(t, 900);
    expect(colorOf('Ejemplo'), isNot(colorOf('Óptica')), reason: 'se resalta el que se está leyendo');
    await rightClick(t, find.text('Ejemplo'));
    expect(find.byKey(const Key('indexAction-rename')), findsOneWidget);
    await t.tap(find.byKey(const Key('indexAction-remove')));
    await settle(t, 400);
    expect(find.byKey(const Key('indexEntry-c')), findsNothing);
    await t.tap(find.byKey(const Key('deskTabSearch')));
    await settle(t, 400);
    await t.enterText(find.byKey(const Key('deskSideSearch')), '2');
    await settle(t, 600);
    expect(find.byKey(const Key('deskSearchSheet')), findsOneWidget);
    await t.enterText(find.byKey(const Key('deskSideSearch')), 'lent');
    await settle(t, 600);
    expect(find.byKey(const Key('deskSearchEntry-b')), findsOneWidget);
    expect(find.byKey(const Key('deskSearchSheet')), findsNothing);
    await t.enterText(find.byKey(const Key('deskSideSearch')), 'zzzz');
    await settle(t, 600);
    expect(find.text('No hay nada con eso.'), findsOneWidget);
    await settle(t, 1000);
  });

  desk('en un lienzo la columna solo tiene índice y búsqueda', (t) async {
    await open(t, canvas: true);
    expect(find.byKey(const Key('sideTabIndex')), findsOneWidget);
    expect(find.byKey(const Key('deskTabSearch')), findsOneWidget);
    expect(find.byKey(const Key('sideTabPages')), findsNothing);
    expect(find.byKey(const Key('deskTabMarked')), findsNothing);
    expect(find.byKey(const Key('addPage')), findsNothing);
    expect(find.byKey(const Key('indexPanel')), findsOneWidget);
    await toolTab(t, 'insert');
    expect(find.byKey(const ValueKey('ribbon-insert-sheet')), findsNothing);
    await settle(t, 1000);
  });

  /// Toca la hoja con la herramienta Texto: se crea un bloque y queda con foco.
  Future<TextBlock> focusText(WidgetTester t) async {
    await t.tapAt(t.getCenter(find.byType(PageEditor)) - const Offset(0, 150));
    await until(t, () => editor(t).doc.texts.isNotEmpty && editor(t).textFields.focused != null);
    await settle(t, 300);
    return editor(t).doc.texts.values.single;
  }

  desk('(#53, #57) un texto largo sigue en las hojas siguientes, que se agregan solas', (t) async {
    await open(t);
    final ed = editor(t);
    final sheets0 = ed.doc.sheetCount;
    final b = await focusText(t);
    final words = [for (var i = 0; i < 1500; i++) 'p$i'];
    final paras = [for (var i = 0; i < words.length; i += 25) words.sublist(i, min(i + 25, words.length)).join(' ')];
    await t.enterText(find.byKey(Key('para-${b.id}-0')), paras.join('\n'));
    await settle(t, 800);
    final blocks = ed.doc.texts.values.toList()..sort((a, c) => a.y.compareTo(c.y));
    expect(blocks.length, greaterThan(1));
    expect(ed.doc.sheetCount, greaterThan(sheets0));
    // ningún bloque pasa del margen de abajo de su hoja, y cada hoja nueva empieza arriba
    for (final x in blocks) {
      final k = ed.doc.sheetOfY(x.y);
      final r = textRect(x, ed.doc.lineAt(x.y));
      expect(r.bottom, lessThanOrEqualTo(k * kSheetStep + kSheetH - bottomMarginUnits('a4') + .5));
      expect(x.x, b.x);
    }
    // no se perdió ni se desordenó ninguna palabra
    final got = blocks.expand((x) => x.body.plainText.split(RegExp(r'\s+'))).where((w) => w.isNotEmpty).toList();
    expect(got, words);
    // el cursor quedó al final de lo pegado
    expect(ed.textFields.focused?.block.id, blocks.last.id);
    await settle(t, 1000);
  });

  desk('(#53) Enter en el último renglón de la hoja: se sigue escribiendo en la hoja siguiente', (t) async {
    await open(t);
    final ed = editor(t);
    final b = await focusText(t);
    final line = ed.doc.lineAt(b.y), k = ed.doc.sheetOfY(b.y);
    final limit = k * kSheetStep + kSheetH - bottomMarginUnits('a4');
    final fit = ((limit - b.y) / line).floor(); // renglones que entran desde el bloque hasta el margen de abajo
    await t.enterText(find.byKey(Key('para-${b.id}-0')), [for (var i = 0; i < fit; i++) 'r$i'].join('\n'));
    await settle(t, 400);
    expect(ed.doc.texts.length, 1, reason: 'la hoja justo llena: todavía no corta');
    // Enter al final del último renglón
    final last = ed.textFields.focused!.fields.last.ctl;
    t.testTextInput.updateEditingValue(
      TextEditingValue(text: '${last.text}\n', selection: TextSelection.collapsed(offset: last.text.length + 1)),
    );
    await settle(t, 400);
    final blocks = ed.doc.texts.values.toList()..sort((a, c) => a.y.compareTo(c.y));
    expect(blocks.length, 2);
    expect(ed.doc.sheetOfY(blocks[1].y), k + 1);
    expect(blocks[0].body.paras.length, fit);
    final cont = ed.textFields.focused!;
    expect(cont.block.id, blocks[1].id, reason: 'el cursor pasó a la hoja siguiente');
    // lo que se escribe va ahí
    final c = cont.fields.first.ctl;
    t.testTextInput.updateEditingValue(
      TextEditingValue(text: '${c.text}hola', selection: TextSelection.collapsed(offset: c.text.length + 4)),
    );
    await settle(t, 300);
    expect(ed.doc.texts[blocks[1].id]!.body.paras.first.text, 'hola');
    expect(ed.doc.texts[blocks[0].id]!.body.paras.last.text, 'r${fit - 1}');
    await settle(t, 1000);
  });

  desk('(#57) bajar con la rueda en el final agrega una hoja, sin mantener', (t) async {
    await open(t);
    final ed = editor(t);
    final n = ed.doc.sheetCount;
    final c = t.getCenter(find.byType(PageEditor));
    ed.scroll.jumpTo(ed.scroll.position.maxScrollExtent);
    await settle(t, 200);
    await t.sendEventToBinding(PointerScrollEvent(position: c, scrollDelta: const Offset(0, 100)));
    await settle(t, 800);
    expect(ed.doc.sheetCount, n + 1);
    expect(ed.scroll.offset, greaterThan(0)); // lleva a la hoja nueva
    // un giro de varios pasos rápidos agrega una sola
    ed.scroll.jumpTo(ed.scroll.position.maxScrollExtent);
    await settle(t, 800);
    for (var i = 0; i < 3; i++) {
      await t.sendEventToBinding(PointerScrollEvent(position: c, scrollDelta: const Offset(0, 100)));
      await t.pump(const Duration(milliseconds: 40));
    }
    await settle(t, 800);
    expect(ed.doc.sheetCount, n + 2);
    // subiendo no agrega
    await t.sendEventToBinding(PointerScrollEvent(position: c, scrollDelta: const Offset(0, -100)));
    await settle(t, 800);
    expect(ed.doc.sheetCount, n + 2);
    await settle(t, 1000);
  });

  desk('(#59) el texto va de corrido: sin recuadro, sin borde en el renglón y sin manija en las hojas', (t) async {
    await open(t);
    final ed = editor(t);
    final b = await focusText(t);
    await t.enterText(find.byKey(Key('para-${b.id}-0')), 'hola');
    await settle(t, 300);
    // otro bloque más abajo, sin foco
    final other = TextBlock(newId('t'), b.x, b.y + 400, b.w, 'chau')..z = ed.doc.nextZ();
    ed.textFields.put(other.id, other);
    ed.setState(() {});
    await settle(t, 300);
    expect(ed.textFields.focused?.block.id, b.id);
    // el bloque con foco no tiene fondo ni borde
    final boxes = t.widgetList<Container>(
      find.ancestor(of: find.byKey(Key('para-${b.id}-0')), matching: find.byType(Container)),
    );
    for (final c in boxes) {
      final d = c.decoration;
      if (d is BoxDecoration) {
        expect(d.color, isNull);
        expect(d.border, isNull);
      }
    }
    // el campo del párrafo no dibuja el borde redondeado del tema
    final deco = t.widget<InputDecorator>(
      find.descendant(of: find.byKey(Key('para-${b.id}-0')), matching: find.byType(InputDecorator)),
    );
    expect(deco.isFocused, isTrue);
    expect(deco.decoration.focusedBorder, InputBorder.none);
    // en las hojas el texto es un flujo: ningún bloque tiene la manija de mover (solo los del lienzo)
    expect(find.byIcon(Symbols.drag_indicator), findsNothing);
    await settle(t, 1000);
  });

  desk('(#58) clic con el mouse en la hoja: el bloque nuevo queda conectado al teclado y se puede escribir', (t) async {
    await open(t);
    await t.tapAt(t.getCenter(find.byType(PageEditor)) - const Offset(0, 150), kind: PointerDeviceKind.mouse);
    await until(t, () => editor(t).textFields.focused != null);
    await settle(t, 300);
    // al tomar el foco el cuadro cambia de aspecto: el campo no se puede armar de nuevo y perder la conexión
    expect(t.testTextInput.hasAnyClients, isTrue);
    t.testTextInput.enterText('hola'); // lo que llega del teclado, sin tocar el campo otra vez
    await settle(t, 200);
    expect(editor(t).doc.texts.values.single.body.paras.first.text, 'hola');
    await settle(t, 1000);
  });

  desk('(#56) modo lectura: solo la hoja, sin editar nada, y Esc vuelve', (t) async {
    await open(t);
    final b = await focusText(t); // un bloque con foco: al entrar al modo lectura se suelta
    await t.enterText(find.byKey(Key('para-${b.id}-0')), 'hola');
    await settle(t, 200);
    await toolTab(t, 'page');
    await tapPanel(t, 'menu-reading');
    expect(screen(t).reading, isTrue);
    expect(find.byType(ToolPanel), findsNothing);
    expect(find.byKey(const Key('desktopSidePanel')), findsNothing);
    expect(find.byType(DesktopStatusBar), findsNothing);
    expect(find.byKey(const Key('newSectionTab')), findsNothing);
    expect(find.byKey(const Key('exitReading')), findsOneWidget);
    expect(editor(t).textFields.focused, isNull);
    // un clic en la hoja no crea texto ni enfoca el que hay
    await t.tapAt(t.getCenter(find.byType(PageEditor)) + const Offset(0, 120), kind: PointerDeviceKind.mouse);
    await settle(t, 300);
    expect(editor(t).doc.texts, hasLength(1));
    expect(editor(t).textFields.focused, isNull);
    // sin panel no se edita; en la barra quedan marcar, bloquear zoom y pantalla completa
    expect(find.byKey(const ValueKey('menu-paste')), findsNothing);
    expect(t.widget<IconButton>(find.descendant(of: find.byKey(const ValueKey('menu-bookmark')), matching: find.byType(IconButton))).onPressed, isNotNull);
    expect(find.byKey(const ValueKey('menu-zoomlock')), findsOneWidget);
    expect(find.byKey(const ValueKey('menu-fullscreen')), findsOneWidget);
    // Esc sale del modo lectura y vuelve todo
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await settle(t, 400);
    expect(screen(t).reading, isFalse);
    expect(find.byType(ToolPanel), findsOneWidget);
    expect(find.byKey(const Key('desktopSidePanel')), findsOneWidget);
    expect(find.byType(DesktopStatusBar), findsOneWidget);
    expect(find.byKey(const Key('newSectionTab')), findsOneWidget);
    await settle(t, 1000);
  });

  desk('(#64) con Título se marca un renglón de un texto largo (recuadro o clic) y sigue al párrafo', (t) async {
    await open(t);
    final b = await focusText(t);
    await t.enterText(find.byKey(Key('para-${b.id}-0')), 'Cónicas\n');
    await settle(t, 200);
    await t.enterText(find.byKey(Key('para-${b.id}-1')), 'Una elipse es el lugar geométrico de los puntos\n');
    await settle(t, 200);
    await t.enterText(find.byKey(Key('para-${b.id}-2')), 'Parábola\n');
    await settle(t, 200);
    await t.enterText(find.byKey(Key('para-${b.id}-3')), 'Otro párrafo más');
    await settle(t, 200);
    expect(b.body.paras, hasLength(4));
    await tapPanel(t, 'ribbon-title');
    expect(editor(t).tools.tool, Tool.title);
    final ed = editor(t);
    final line = ed.doc.lineAt(b.y);
    // de la hoja a la pantalla: desde la esquina del primer párrafo, con la escala del editor
    Offset screen(double x, double y) => t.getTopLeft(find.byKey(Key('para-${b.id}-0'))) +
        Offset((x - b.x) * ed.scale, (y - b.y) * ed.scale);
    // recuadro sobre el primer renglón, más angosto que el bloque
    final g = await t.startGesture(screen(b.x - 4, b.y + line * .15), kind: PointerDeviceKind.mouse);
    await g.moveTo(screen(b.x + 120, b.y + line * .5));
    await g.moveTo(screen(b.x + 160, b.y + line * .85));
    await g.up();
    await settle(t, 400);
    expect(find.byKey(const Key('headingName')), findsOneWidget);
    expect(t.widget<TextField>(find.byKey(const Key('headingName'))).controller!.text, 'Cónicas');
    await t.tap(find.byKey(const Key('headingOk')));
    await settle(t, 400);
    final heads = ed.doc.sheets.first.heads;
    expect(heads, hasLength(1));
    expect(heads.single.title, 'Cónicas');
    expect(heads.single.ids, [b.id]);
    // un clic sobre el tercer párrafo marca "Parábola", a la altura de ese renglón
    final p3 = layoutBlock(b, line).paras[2];
    await t.tapAt(screen(b.x + p3.left + 10, b.y + p3.center.dy), kind: PointerDeviceKind.mouse);
    await settle(t, 400);
    expect(t.widget<TextField>(find.byKey(const Key('headingName'))).controller!.text, 'Parábola');
    await t.tap(find.byKey(const Key('headingOk')));
    await settle(t, 400);
    final second = ed.doc.sheets.first.heads.firstWhere((h) => h.title == 'Parábola');
    expect(second.y, closeTo(b.y + p3.top, 1));
    // si el bloque se mueve, el título lo sigue
    ed.doc.markDirtyElement(b);
    b.y += line;
    syncHeadings(ed.doc);
    expect(second.y, closeTo(b.y + p3.top, 1));
    await settle(t, 1000);
  });

  desk('(#61) con muchos párrafos, escribir en uno no rearma los demás', (t) async {
    await open(t);
    final b = await focusText(t);
    // que entre en la hoja (en PC lo que no entra sigue en la hoja siguiente, #53)
    final text = List.filled(10, 'Lorem ipsum dolor sit amet.').join('\n\n');
    await t.enterText(find.byKey(Key('para-${b.id}-0')), text);
    await settle(t, 600);
    final f = editor(t).textFields.focused!;
    expect(editor(t).doc.texts.length, 1);
    expect(f.fields.length, 19);
    final last = f.fields.length - 1;
    await t.showKeyboard(find.byKey(Key('para-${b.id}-$last')));
    await settle(t, 300);
    var fields = 0;
    debugOnRebuildDirtyWidget = (e, _) {
      if (e.widget is TextField) fields++;
    };
    addTearDown(() => debugOnRebuildDirtyWidget = null);
    final c = f.fields[last].ctl;
    t.testTextInput.updateEditingValue(
      TextEditingValue(text: '${c.text}x', selection: TextSelection.collapsed(offset: c.text.length + 1)),
    );
    await t.pump();
    debugOnRebuildDirtyWidget = null;
    expect(editor(t).doc.texts[b.id]!.body.paras.last.text, endsWith('amet.x'));
    expect(fields, lessThanOrEqualTo(1)); // antes: los 19
    // los otros párrafos se siguen viendo y editando
    expect(find.byKey(Key('para-${b.id}-0')), findsOneWidget);
    await settle(t, 1000);
  });

  desk('con un bloque de texto con foco el panel trae el formato y no hay barra de formato abajo', (t) async {
    await open(t);
    expect(find.byType(FormatBar), findsNothing);
    final b = await focusText(t);
    expect(find.byKey(const ValueKey('ribbon-fmt-bold')), findsOneWidget);
    expect(find.byKey(const ValueKey('ribbon-fmt-style')), findsOneWidget);
    expect(find.byType(FormatBar), findsNothing);
    await t.enterText(find.byKey(Key('para-${b.id}-0')), 'hola mundo');
    await t.pump();
    editor(t).textFields.editor(b.id)!.fields[0].ctl.selection = const TextSelection(baseOffset: 1, extentOffset: 5);
    await t.pump();
    await tapPanel(t, 'ribbon-fmt-bold');
    expect(editor(t).textFields.focused, isNotNull, reason: 'tocar un botón de formato no saca el foco');
    expect(b.body.paras[0].runs.map((r) => (r.text, r.style.bold)), [('hola', true), (' mundo', false)]);
    // los colores tampoco sacan el foco
    await tapPanel(t, 'color-ffb91c1c');
    expect(editor(t).textFields.focused, isNotNull);
    await settle(t, 1000);
  });

  desk('la fuente se elige desde el menú del panel y se vuelve a la automática', (t) async {
    await open(t);
    final b = await focusText(t);
    await t.enterText(find.byKey(Key('para-${b.id}-0')), 'hola mundo');
    await t.pump();
    editor(t).textFields.editor(b.id)!.fields[0].ctl.selection = const TextSelection(baseOffset: 1, extentOffset: 5);
    await t.pump();
    await tapPanel(t, 'ribbon-fmt-font');
    await t.tap(find.byKey(const Key('fmt-font-serif')));
    await settle(t, 300);
    expect(b.body.paras[0].runs.map((r) => (r.text, r.style.font)), [('hola', 'serif'), (' mundo', null)]);
    expect(editor(t).textFields.focused, isNotNull, reason: 'el menú de fuentes no saca el foco');
    editor(t).textFields.editor(b.id)!.fields[0].ctl.selection = const TextSelection(baseOffset: 1, extentOffset: 5);
    await t.pump();
    await tapPanel(t, 'ribbon-fmt-font');
    await t.tap(find.byKey(const Key('fmt-font-auto')));
    await settle(t, 300);
    expect(b.body.paras[0].runs.single.style.font, isNull);
    await settle(t, 1000);
  });

  desk('sin bloque con foco el formato queda atenuado y los favoritos están en Dibujar', (t) async {
    await open(t);
    expect(editor(t).textFields.focused, isNull);
    await tapPanel(t, 'ribbon-fmt-bold'); // no hace nada
    expect(editor(t).doc.texts, isEmpty);
    await toolTab(t, 'draw');
    expect(find.byKey(const ValueKey('moreColors')), findsOneWidget);
    expect(find.byKey(const ValueKey('ribbon-fmt-bold')), findsNothing);
    await toolTab(t, 'home');
    await focusText(t);
    await toolTab(t, 'draw');
    expect(find.byKey(const ValueKey('ribbon-fmt-bold')), findsNothing);
    await settle(t, 1000);
  });

  desk('en una ventana chica nada desborda, en ninguna pestaña', (t) async {
    await open(t);
    t.view.physicalSize = const Size(900, 600);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await settle(t, 600);
    for (final tab in ['insert', 'draw', 'page', 'home']) {
      await toolTab(t, tab);
    }
    for (final k in ['deskTabMarked', 'sideTabIndex', 'deskTabSearch', 'sideTabPages']) {
      await t.tap(find.byKey(Key(k)));
      await settle(t, 300);
    }
    expect(t.takeException(), isNull);
    await settle(t, 1000);
  });

  desk('el corrector se prende y apaga desde el panel', (t) async {
    await open(t);
    spellOn() => t.widget<Semantics>(
      find.descendant(of: find.byKey(const ValueKey('deskSpellCheck')), matching: find.byType(Semantics)).first,
    ).properties.selected;
    expect(spellOn(), isTrue);
    await tapPanel(t, 'deskSpellCheck');
    expect(spellOn(), isFalse);
    await settle(t, 1000);
  });

  desk('la flecha de la barra de título vuelve a la biblioteca', (t) async {
    await open(t);
    expect(find.byKey(const Key('back')), findsOneWidget);
    await t.tap(find.byKey(const Key('back')));
    await until(t, () => find.byType(NotebookScreen).evaluate().isEmpty);
    await settle(t, 400);
    expect(find.text('Escritorio'), findsWidgets);
  });

  testWidgets('la barra de estado no desborda y muestra el estado de la sincronización', (t) async {
    t.view.physicalSize = const Size(1000, 300);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final sync = _FakeSync(Storage(root: root, options: _opts), SyncStatus.synced);
    addTearDown(sync.dispose);
    await t.pumpWidget(
      l10nApp(
        Scaffold(
          body: Align(
            alignment: Alignment.bottomCenter,
            child: DesktopStatusBar(
            nb: Notebook.create('x'),
            doc: () => null,
            curSheet: () => 0,
            refresh: ValueNotifier(0),
            editor: () => null,
            sync: sync,
            onOpenSync: () {},
            ),
          ),
        ),
      ),
    );
    expect(t.takeException(), isNull);
    expect(find.text('Sincronizado'), findsOneWidget);
    expect(t.getSize(find.byKey(const Key('desktopStatusBar'))).height, 32);
    for (final (st, txt) in [
      (SyncStatus.syncing, 'Sincronizando…'),
      (SyncStatus.pending, 'Cambios sin subir'),
      (SyncStatus.offline, 'Sin conexión'),
      (SyncStatus.error, 'Error de sincronización'),
      (SyncStatus.signedOut, 'Sin conectar'),
      (SyncStatus.expired, 'Volvé a conectar'),
    ]) {
      sync.set(st);
      await t.pump();
      expect(find.text(txt), findsOneWidget);
      expect(t.takeException(), isNull);
    }
    sync.set(SyncStatus.off);
    await t.pump();
    expect(find.byKey(const Key('deskSyncStatus')), findsNothing);
  });

  testWidgets('con la plataforma de la tablet se ve la interfaz táctil de siempre', (t) async {
    await open(t);
    expect(find.byType(NotebookTopBar), findsOneWidget);
    expect(find.byType(EditorToolbar), findsOneWidget);
    expect(find.byType(ToolPanel), findsNothing);
  });

  testWidgets('(11) en la tablet no hay botón de goma', (t) async {
    await open(t);
    expect(find.byKey(const ValueKey('ribbon-eraser')), findsNothing);
    expect(find.descendant(of: find.byType(EditorToolbar), matching: find.byIcon(Symbols.ink_eraser)), findsNothing);
    expect(find.byIcon(Symbols.ink_eraser), findsNothing);
  });
}
