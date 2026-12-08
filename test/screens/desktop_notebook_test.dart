import 'dart:io';

import 'package:apuntes/app/app.dart';
import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/data/storage.dart';
import 'package:apuntes/features/editor/page_editor/page_editor.dart';
import 'package:apuntes/features/editor/panels/toolbar.dart';
import 'package:apuntes/features/notebook/desktop/desktop_ribbon.dart';
import 'package:apuntes/features/notebook/desktop/desktop_sections_tabs.dart';
import 'package:apuntes/features/notebook/notebook_screen.dart';
import 'package:apuntes/features/notebook/notebook_top_bar.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// El cuaderno con la interfaz de escritorio (plataforma linux): menú, cinta, pestañas de sección, panel lateral.
/// Con la plataforma de siempre (android) tiene que verse la interfaz táctil.
void main() {
  late Directory root;

  setUp(() async {
    Storage.useIsolates = false;
    root = await Directory.systemTemp.createTemp('apuntes_desktop_ui');
  });
  tearDown(() async {
    Storage.useIsolates = true;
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

  Future<void> seed({bool sections = false}) async {
    final nb = Notebook.create('Escritorio');
    if (sections) nb.addSection('Práctica');
    final d = NotebookDoc(nb);
    final s = Storage(root: root);
    await s.init();
    await s.saveNotebook(d);
    await s.saveIndex(NotesIndex(notebooks: [nb]));
  }

  Future<void> open(WidgetTester t, {bool sections = false}) async {
    t.view.physicalSize = const Size(1440, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      if (!d.exceptionAsString().contains('overflowed')) prev?.call(d);
    };
    addTearDown(() => FlutterError.onError = prev);
    await t.runAsync(() => seed(sections: sections));
    await t.pumpWidget(ApuntesApp(root: root));
    await until(t, () => find.byKey(const Key('nb-Escritorio')).evaluate().isNotEmpty);
    await t.tap(find.byKey(const Key('nb-Escritorio')));
    await until(t, () => find.byType(PageEditor).evaluate().isNotEmpty);
    await settle(t, 400);
  }

  PageEditorState editor(WidgetTester t) => t.state<PageEditorState>(find.byType(PageEditor));
  NotebookScreenState screen(WidgetTester t) => t.state<NotebookScreenState>(find.byType(NotebookScreen));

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

  desk('la cinta tiene las 5 pestañas y sus herramientas cambian la herramienta', (t) async {
    await open(t);
    expect(find.byType(DesktopRibbon), findsOneWidget);
    for (final n in ['home', 'draw', 'insert', 'page', 'view']) {
      expect(find.byKey(ValueKey('ribbon-tab-$n')), findsOneWidget);
    }
    expect(find.byKey(const ValueKey('ribbon-paint')), findsNothing);
    await t.tap(find.byKey(const ValueKey('ribbon-tab-draw')));
    await settle(t, 200);
    expect(find.byKey(const ValueKey('ribbon-paint')), findsOneWidget);
    expect(find.byKey(const ValueKey('ribbon-laser')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('ribbon-pen')));
    await settle(t, 200);
    expect(editor(t).tools.tool, Tool.pen);
  });

  desk('la barra de menús tiene sus seis menús y Insertar > Nota adhesiva agrega una nota', (t) async {
    await open(t);
    for (final m in ['file', 'edit', 'view', 'insert', 'page', 'help']) {
      expect(find.byKey(ValueKey('menu-$m')), findsOneWidget);
    }
    expect(editor(t).doc.items.values.where((i) => i.type == 'sticky'), isEmpty);
    await t.tap(find.byKey(const ValueKey('menu-insert')));
    await settle(t, 300);
    await t.tap(find.byKey(const ValueKey('menu-insert-sticky')));
    await settle(t, 400);
    expect(editor(t).doc.items.values.where((i) => i.type == 'sticky'), hasLength(1));
    await settle(t, 1000); // el guardado diferido termina antes de cerrar el test
  });

  desk('las pestañas de sección: clic en la segunda la activa', (t) async {
    await open(t, sections: true);
    expect(screen(t).nb.activeSection.name, 'General');
    await t.tap(find.descendant(of: find.byType(DesktopSectionTabs), matching: find.text('Práctica')));
    await until(t, () => screen(t).nb.activeSection.name == 'Práctica');
    await settle(t, 600);
    expect(screen(t).nb.activeSection.name, 'Práctica');
  });

  desk('el panel lateral alterna Índice y Páginas y Ctrl+\\ lo oculta', (t) async {
    await open(t);
    expect(find.byKey(const Key('desktopSidePanel')), findsOneWidget);
    expect(find.byKey(const Key('indexPanel')), findsOneWidget);
    await t.tap(find.byKey(const Key('sideTabPages')));
    await settle(t, 400);
    expect(find.byKey(const Key('pagesPanel')), findsOneWidget);
    expect(find.byKey(const Key('indexPanel')), findsNothing);
    await t.tap(find.byKey(const Key('sideTabIndex')));
    await settle(t, 400);
    expect(find.byKey(const Key('indexPanel')), findsOneWidget);
    await t.sendKeyDownEvent(LogicalKeyboardKey.controlLeft);
    await t.sendKeyEvent(LogicalKeyboardKey.backslash);
    await t.sendKeyUpEvent(LogicalKeyboardKey.controlLeft);
    await settle(t, 400);
    expect(find.byKey(const Key('desktopSidePanel')), findsNothing);
  });

  testWidgets('con la plataforma de la tablet se ve la interfaz táctil de siempre', (t) async {
    await open(t);
    expect(find.byType(NotebookTopBar), findsOneWidget);
    expect(find.byType(EditorToolbar), findsOneWidget);
    expect(find.byType(DesktopRibbon), findsNothing);
  });
}
