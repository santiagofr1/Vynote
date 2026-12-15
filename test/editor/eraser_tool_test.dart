import 'dart:io';

import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/data/storage.dart';
import 'package:apuntes/features/editor/page_editor/page_editor.dart';
import 'package:apuntes/features/editor/tools/ink.dart';
import 'package:apuntes/l10n/l10n.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// La goma como herramienta propia (escritorio): el botón principal del mouse borra sin apretar nada más.
void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('apuntes_eraser'));
  tearDown(() => root.deleteSync(recursive: true));

  test('penActionFor: con la goma, el mouse y el lápiz borran; el dedo no', () {
    PointerDownEvent down(PointerDeviceKind k, int b) => PointerDownEvent(kind: k, buttons: b);
    expect(penActionFor(down(PointerDeviceKind.mouse, kPrimaryMouseButton), Tool.eraser), PenAction.erase);
    expect(penActionFor(down(PointerDeviceKind.stylus, kPrimaryButton), Tool.eraser), PenAction.erase);
    expect(penActionFor(down(PointerDeviceKind.touch, kPrimaryButton), Tool.eraser), isNull);
  });

  testWidgets('con Tool.eraser, arrastrar el mouse (botón principal) sobre un trazo lo borra', (t) async {
    t.view.physicalSize = const Size(1600, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final doc = NotebookDoc(Notebook.create('T'));
    doc.strokes['s1'] = Stroke('s1', 'pen', '#000000', 2, [100, 300, .5, 200, 300, .5, 300, 300, .5]);
    final store = Storage(root: root);
    await t.runAsync(store.init);
    final tools = ToolState()..tool = Tool.eraser;
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: L.supportedLocales,
        locale: const Locale('es'),
        home: Scaffold(
          body: PageEditor(doc: doc, tools: tools, store: store, onChanged: () {}, onPrefsChanged: () {}),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 300));
    final ed = t.state<PageEditorState>(find.byType(PageEditor));
    final layers = find
        .descendant(of: find.byType(PageEditor), matching: find.byType(Listener))
        .evaluate()
        .map((e) => e.renderObject as RenderBox)
        .firstWhere((b) => b.hasSize && (b.size.width - kW * ed.scale).abs() < .5);
    Offset g(Offset p) => layers.localToGlobal(p * ed.scale);
    final gesture = await t.startGesture(g(const Offset(80, 300)), kind: PointerDeviceKind.mouse);
    for (final x in [150.0, 220.0, 320.0]) {
      await gesture.moveTo(g(Offset(x, 300)));
      await t.pump();
    }
    await gesture.up();
    await t.pump(const Duration(milliseconds: 10));
    expect(doc.strokes, isEmpty);
  });
}
