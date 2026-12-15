import 'dart:io';

import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/data/storage.dart';
import 'package:apuntes/features/editor/page_editor/page_editor.dart';
import 'package:apuntes/features/editor/tools/rich_editing/rich_editing.dart';
import 'package:apuntes/l10n/l10n.dart';
import 'package:apuntes/rendering/text_flow.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('apuntes_sel'));
  tearDown(() => root.deleteSync(recursive: true));

  const shift = LogicalKeyboardKey.shiftLeft, ctrl = LogicalKeyboardKey.controlLeft;

  /// Una hoja con el texto "uno / dos / tres" (tres párrafos) y la herramienta Texto.
  Future<(PageEditorState, BlockEditor)> open(WidgetTester t) async {
    t.view.physicalSize = const Size(1600, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final doc = NotebookDoc(Notebook.create('T'));
    doc.texts['a'] = TextBlock('a', flowLeft(doc.sizeAt(300)), doc.snapTextY(300), flowWidth(doc.sizeAt(300)), 'uno\ndos\ntres');
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: L.supportedLocales,
        locale: const Locale('es'),
        home: Scaffold(
          body: PageEditor(
            doc: doc,
            tools: ToolState()..tool = Tool.text,
            store: Storage(root: root),
            onChanged: () {},
            onPrefsChanged: () {},
          ),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 300));
    final ed = t.state<PageEditorState>(find.byType(PageEditor));
    final be = ed.texts.editor('a')!;
    return (ed, be);
  }

  Future<void> settle(WidgetTester t) async {
    await t.pump(const Duration(milliseconds: 100));
    await t.pump(const Duration(milliseconds: 100));
  }

  Future<void> focusAt(WidgetTester t, BlockEditor be, int para, int off) async {
    be.focusAt(para, off);
    await settle(t);
  }

  /// [k] con las teclas [mods] apretadas.
  Future<void> key(WidgetTester t, LogicalKeyboardKey k, {List<LogicalKeyboardKey> mods = const [], String? char}) async {
    for (final m in mods) {
      await t.sendKeyDownEvent(m);
    }
    await t.sendKeyDownEvent(k, character: char);
    await t.sendKeyUpEvent(k);
    for (final m in mods.reversed) {
      await t.sendKeyUpEvent(m);
    }
    await t.pump();
  }

  testWidgets('Shift+derecha al final de un párrafo crea la selección entre párrafos y Shift+abajo la sigue estirando', (t) async {
    final (_, be) = await open(t);
    await focusAt(t, be, 0, 3);
    await key(t, LogicalKeyboardKey.arrowRight, mods: [shift]);
    expect(be.across, (3, 4));
    expect(be.acrossAnchor, 3);
    await key(t, LogicalKeyboardKey.arrowDown, mods: [shift]);
    expect(be.across!.$1, 3);
    expect(be.across!.$2, greaterThan(4));
    expect(be.body.locate(be.across!.$2).para, 2, reason: 'una línea más abajo: el tercer párrafo');
  });

  testWidgets('Shift+izquierda que vuelve al punto de partida deja el cursor sin selección entre párrafos', (t) async {
    final (_, be) = await open(t);
    await focusAt(t, be, 1, 0);
    await key(t, LogicalKeyboardKey.arrowLeft, mods: [shift]);
    expect(be.across, (3, 4));
    await key(t, LogicalKeyboardKey.arrowRight, mods: [shift]);
    expect(be.across, isNull);
    expect(be.globalSel, (4, 4));
  });

  testWidgets('Shift+izquierda que vuelve al mismo párrafo pasa a selección nativa del campo, con su dirección', (t) async {
    final (_, be) = await open(t);
    await focusAt(t, be, 1, 1); // uno / d|os / tres
    await key(t, LogicalKeyboardKey.arrowLeft, mods: [shift]); // lo resuelve el campo
    await key(t, LogicalKeyboardKey.arrowLeft, mods: [shift]); // cruza al párrafo de arriba
    expect(be.across, (3, 5));
    await key(t, LogicalKeyboardKey.arrowRight, mods: [shift]);
    expect(be.across, isNull);
    final s = be.fields[1].ctl.selection;
    expect((s.baseOffset, s.extentOffset), (2, 1), reason: 'base en la d (offset 1 + guía), extremo al principio');
    expect(be.globalSel, (4, 5));
  });

  testWidgets('flecha sin Shift con selección entre párrafos la colapsa al principio o al final', (t) async {
    final (_, be) = await open(t);
    await focusAt(t, be, 0, 0);
    be.selectAcross(2, 9);
    await key(t, LogicalKeyboardKey.arrowRight);
    expect(be.across, isNull);
    expect(be.globalSel, (9, 9));
    be.selectAcross(2, 9);
    await key(t, LogicalKeyboardKey.arrowLeft);
    expect(be.globalSel, (2, 2));
  });

  testWidgets('Ctrl+A con tres párrafos selecciona todo el bloque (#85)', (t) async {
    final (_, be) = await open(t);
    await focusAt(t, be, 2, 2);
    await key(t, LogicalKeyboardKey.keyA, mods: [ctrl]);
    expect(be.across, (0, be.body.length));
    expect(be.acrossText, 'uno\ndos\ntres');
  });

  testWidgets('Ctrl+A con un solo párrafo selecciona todo el campo', (t) async {
    final (ed, be) = await open(t);
    ed.doc.texts['a']!.text = 'solo uno';
    be.replaceModel(ed.doc.texts['a']!);
    await settle(t);
    await focusAt(t, be, 0, 2);
    await key(t, LogicalKeyboardKey.keyA, mods: [ctrl]);
    final s = be.fields[0].ctl.selection;
    expect((s.start, s.end), (1, 9));
  });

  testWidgets('escribir con una selección entre párrafos la reemplaza', (t) async {
    final (_, be) = await open(t);
    await focusAt(t, be, 0, 1);
    await key(t, LogicalKeyboardKey.keyA, mods: [ctrl]);
    await key(t, LogicalKeyboardKey.keyX, char: 'x');
    expect(be.across, isNull);
    expect(be.body.plainText, 'x');
    expect(be.fields.length, 1);
  });

  testWidgets('Enter con una selección entre párrafos borra el rango y parte el párrafo', (t) async {
    final (_, be) = await open(t);
    await focusAt(t, be, 0, 2);
    be.selectAcross(2, 9);
    await key(t, LogicalKeyboardKey.enter);
    expect(be.body.plainText, 'un\nres');
    expect(be.across, isNull);
  });

  testWidgets('Shift+clic con el mouse en otro párrafo arma la selección entre párrafos', (t) async {
    final (_, be) = await open(t);
    await focusAt(t, be, 0, 1);
    await t.sendKeyDownEvent(shift);
    final r = t.getRect(find.byKey(const Key('para-a-2')));
    await t.tapAt(Offset(r.right - 4, r.center.dy), kind: PointerDeviceKind.mouse);
    await t.pump();
    await settle(t);
    await t.sendKeyUpEvent(shift);
    expect(be.across, isNotNull);
    expect(be.across!.$1, 1);
    expect(be.body.locate(be.across!.$2).para, 2);
  });
}
