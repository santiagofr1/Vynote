import 'dart:io';

import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/core/domain/ports.dart';
import 'package:apuntes/data/storage.dart';
import 'package:apuntes/features/editor/page_editor/items_layer.dart';
import 'package:apuntes/features/editor/page_editor/page_editor.dart';
import 'package:apuntes/features/editor/spell/spell_service.dart';
import 'package:apuntes/features/settings/settings_screen.dart';
import 'package:apuntes/l10n/l10n.dart';
import 'package:apuntes/l10n/language_settings.dart';
import 'package:apuntes/platform/updates.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/l10n_app.dart';

/// Motor falso: marca cada "aplicacion" y sugiere "aplicación".
class _Fake implements SpellEngine {
  @override
  Future<List<SpellIssue>?> check(String text, String lang) async => [
    for (final m in RegExp('aplicacion').allMatches(text)) SpellIssue(m.start, m.end, const ['aplicación', 'aplicaciones']),
  ];
}

class _Sink implements PrefsSink {
  final saved = <Map<String, dynamic>>[];
  @override
  Future<void> savePrefs(Map<String, dynamic> p) async => saved.add(p);
}

void main() {
  late Directory root;
  setUp(() {
    root = Directory.systemTemp.createTempSync('apuntes_spell');
    spellEngineOverride = _Fake();
  });
  tearDown(() {
    spellEngineOverride = null;
    root.deleteSync(recursive: true);
  });

  Future<PageEditorState> open(WidgetTester t) async {
    t.view.physicalSize = const Size(1600, 1000);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: L.supportedLocales,
        locale: const Locale('es'),
        home: Scaffold(
          body: PageEditor(
            doc: NotebookDoc(Notebook.create('T')),
            tools: ToolState(),
            store: Storage(root: root),
            onChanged: () {},
            onPrefsChanged: () {},
          ),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 300));
    return t.state<PageEditorState>(find.byType(PageEditor));
  }

  testWidgets('bloque de texto: subraya la palabra y la corrige desde el menú sin perder el formato', (t) async {
    final ed = await open(t);
    await t.tap(find.byTooltip('Texto con teclado'));
    await t.pump(const Duration(milliseconds: 700));
    final b = ed.doc.texts.values.single;
    final field = find.byKey(Key('para-${b.id}-0'));
    await t.enterText(field, 'hola aplicacion');
    // el formato: "hola" en negrita (se lo pone el modelo, como la barra de formato)
    final editor = ed.texts.editor(b.id)!;
    await t.pump(const Duration(milliseconds: 500));
    final ctl = editor.fields[0].ctl;
    expect(ctl.spell, hasLength(1));
    expect((ctl.spell.single.start, ctl.spell.single.end), (5, 15));
    final span = ctl.buildTextSpan(context: t.element(field), withComposing: false);
    expect(span.toPlainText().endsWith('hola aplicacion'), isTrue);

    // menú contextual con el cursor al final de la palabra
    final state = t.state<EditableTextState>(find.descendant(of: field, matching: find.byType(EditableText)));
    state.showToolbar();
    await t.pump();
    // el menú sigue andando aunque la burbuja también ofrezca la corrección
    expect(find.descendant(of: find.byType(AdaptiveTextSelectionToolbar), matching: find.text('aplicación')), findsOneWidget);
    expect(find.descendant(of: find.byType(AdaptiveTextSelectionToolbar), matching: find.text('Ignorar')), findsOneWidget);
    await t.tap(find.descendant(of: find.byType(AdaptiveTextSelectionToolbar), matching: find.text('aplicación')));
    await t.pump(const Duration(milliseconds: 500));
    expect(ctl.content, 'hola aplicación');
    expect(ed.doc.texts.values.single.body.plainText, 'hola aplicación');
    await t.pump(const Duration(milliseconds: 500));
    expect(ctl.spell, isEmpty);
  });

  testWidgets('bloque de texto: el formato del resto del párrafo se mantiene al corregir', (t) async {
    final ed = await open(t);
    await t.tap(find.byTooltip('Texto con teclado'));
    await t.pump(const Duration(milliseconds: 700));
    final b = ed.doc.texts.values.single;
    final field = find.byKey(Key('para-${b.id}-0'));
    await t.enterText(field, 'hola aplicacion fin');
    final editor = ed.texts.editor(b.id)!;
    editor.body; // el modelo ya tiene el texto
    ed.doc.texts[b.id]!.body = RichBody([
      Para([const Run('hola ', RunStyle(bold: true)), const Run('aplicacion fin')]),
    ]);
    editor.replaceModel(ed.doc.texts[b.id]!);
    await t.pump(const Duration(milliseconds: 500));
    final ctl = editor.fields[0].ctl;
    final state = t.state<EditableTextState>(find.descendant(of: field, matching: find.byType(EditableText)));
    ctl.selection = const TextSelection.collapsed(offset: 9);
    await t.pump();
    state.showToolbar();
    await t.pump();
    await t.tap(find.descendant(of: find.byType(AdaptiveTextSelectionToolbar), matching: find.text('aplicación')));
    await t.pump(const Duration(milliseconds: 500));
    final runs = ed.doc.texts.values.single.body.paras[0].runs;
    expect(runs.first.text, 'hola ');
    expect(runs.first.style.bold, isTrue);
    expect(runs.map((r) => r.text).join(), 'hola aplicación fin');
    expect(runs.last.style.bold, isFalse);
  });

  testWidgets('nota adhesiva: subraya, corrige y avisa para guardar', (t) async {
    final changes = <String>[];
    await t.pumpWidget(
      l10nApp(
        Scaffold(
          body: StickyField(text: 'hola aplicacion', fontSize: 16, onChanged: changes.add),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 500));
    final c = t.widget<TextField>(find.byType(TextField)).controller!;
    final span = c.buildTextSpan(context: t.element(find.byType(TextField)), withComposing: false);
    expect(span.children!.length, 2);
    expect((span.children![1] as TextSpan).style!.decorationStyle, TextDecorationStyle.wavy);
    await t.tap(find.byType(TextField));
    await t.pump();
    c.selection = const TextSelection.collapsed(offset: 8);
    t.state<EditableTextState>(find.byType(EditableText)).showToolbar();
    await t.pump();
    await t.tap(find.descendant(of: find.byType(AdaptiveTextSelectionToolbar), matching: find.text('aplicación')));
    await t.pump(const Duration(milliseconds: 500));
    expect(c.text, 'hola aplicación');
    expect(changes.last, 'hola aplicación');
  });

  testWidgets('bloque de texto: la burbuja sugiere sobre la palabra y tocar la sugerencia la corrige', (t) async {
    final ed = await open(t);
    await t.tap(find.byTooltip('Texto con teclado'));
    await t.pump(const Duration(milliseconds: 700));
    final b = ed.doc.texts.values.single;
    final field = find.byKey(Key('para-${b.id}-0'));
    await t.enterText(field, 'hola aplicacion');
    await t.pump(const Duration(milliseconds: 500));
    final ctl = ed.texts.editor(b.id)!.fields[0].ctl;
    expect(ctl.spell, hasLength(1));
    ctl.selection = const TextSelection.collapsed(offset: 8);
    await t.pump();
    expect(find.byKey(const Key('spellBubble')), findsOneWidget);
    // arriba de la palabra, no encima del texto
    expect(t.getRect(find.byKey(const Key('spellBubble'))).bottom, lessThan(t.getRect(field).bottom));
    await t.tap(find.byKey(const Key('spellSuggest-0')));
    await t.pump(const Duration(milliseconds: 500));
    expect(ctl.content, 'hola aplicación');
    expect(ed.doc.texts.values.single.body.plainText, 'hola aplicación');
    expect(find.byKey(const Key('spellBubble')), findsNothing);
  });

  testWidgets('nota adhesiva: la burbuja corrige y avisa para guardar', (t) async {
    final changes = <String>[];
    await t.pumpWidget(
      l10nApp(
        Scaffold(
          body: Padding(
            padding: const EdgeInsets.only(top: 150),
            child: SizedBox(
              height: 100,
              child: StickyField(text: 'hola aplicacion', fontSize: 16, onChanged: changes.add),
            ),
          ),
        ),
      ),
    );
    await t.pump(const Duration(milliseconds: 500));
    final c = t.widget<TextField>(find.byType(TextField)).controller!;
    await t.tap(find.byType(TextField));
    await t.pump();
    c.selection = const TextSelection.collapsed(offset: 8);
    await t.pump();
    await t.tap(find.byKey(const Key('spellSuggest-0')));
    await t.pump(const Duration(milliseconds: 500));
    expect(c.text, 'hola aplicación');
    expect(changes.last, 'hola aplicación');
    expect(find.byKey(const Key('spellBubble')), findsNothing);
  });

  testWidgets('ajustes: el interruptor del corrector guarda spellCheck', (t) async {
    final sink = _Sink();
    final lang = LanguageSettings();
    await t.pumpWidget(
      LanguageScope(
        settings: lang,
        child: l10nApp(SettingsScreen(store: sink, updates: UpdatePrefs(), onCheckUpdates: () async {})),
      ),
    );
    await t.pump(const Duration(milliseconds: 300));
    final sw = find.byKey(const Key('settingsSpellCheck'));
    await t.ensureVisible(sw);
    expect(t.widget<SwitchListTile>(sw).value, isTrue);
    await t.tap(sw);
    await t.pump();
    expect(t.widget<SwitchListTile>(sw).value, isFalse);
    expect(sink.saved.last, {'spellCheck': false});
    expect(lang.spellCheck, isFalse);
  });
}
