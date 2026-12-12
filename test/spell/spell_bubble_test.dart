import 'package:apuntes/features/editor/spell/spell_bubble.dart';
import 'package:apuntes/features/editor/spell/spell_menu.dart';
import 'package:apuntes/features/editor/spell/spell_service.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/l10n_app.dart';

/// Un campo de texto plano con la burbuja y una lista de palabras mal escritas fija.
class _Harness {
  final c = SpellTextController(text: 'hola aplicacion fin');
  final focus = FocusNode();
  final changed = ChangeNotifier();
  var issues = const <SpellIssue>[
    SpellIssue(5, 15, ['aplicación', 'aplicaciones', 'aplicador', 'otra']),
  ];
  final replaced = <(SpellIssue, String)>[];
  final ignored = <String>[];
  final outerKeys = <LogicalKeyboardKey>[];

  Widget app() => l10nApp(
    Scaffold(
      body: Padding(
        padding: const EdgeInsets.only(top: 120, left: 20),
        child: Focus(
          canRequestFocus: false,
          onKeyEvent: (_, e) {
            if (e is KeyDownEvent) outerKeys.add(e.logicalKey);
            return KeyEventResult.ignored;
          },
          child: SpellBubble(
            controller: c,
            focus: focus,
            issues: () => issues,
            lead: 0,
            issuesChanged: changed,
            onReplace: (i, w) => replaced.add((i, w)),
            onIgnore: ignored.add,
            child: TextField(controller: c, focusNode: focus, maxLines: null),
          ),
        ),
      ),
    ),
  );
}

void main() {
  late _Harness h;
  setUp(() => h = _Harness());

  Future<void> open(WidgetTester t) async {
    await t.pumpWidget(h.app());
    await t.tap(find.byType(TextField));
    await t.pump();
  }

  Future<void> caret(WidgetTester t, int o) async {
    h.c.selection = TextSelection.collapsed(offset: o);
    await t.pump();
  }

  testWidgets('aparece con el cursor dentro de la palabra o justo al final, y no en una palabra bien escrita', (t) async {
    await open(t);
    await caret(t, 2);
    expect(find.byKey(const Key('spellBubble')), findsNothing);
    await caret(t, 8);
    expect(find.byKey(const Key('spellBubble')), findsOneWidget);
    expect(find.byKey(const Key('spellSuggest-0')), findsOneWidget);
    expect(find.byKey(const Key('spellSuggest-2')), findsOneWidget);
    expect(find.byKey(const Key('spellSuggest-3')), findsNothing, reason: 'hasta 3 sugerencias');
    await caret(t, 15);
    expect(find.byKey(const Key('spellBubble')), findsOneWidget, reason: 'cursor justo después de la palabra');
    await caret(t, 17);
    expect(find.byKey(const Key('spellBubble')), findsNothing);
    // arriba de la palabra
    await caret(t, 8);
    final bubble = t.getRect(find.byKey(const Key('spellBubble')));
    final field = t.getRect(find.byType(TextField));
    expect(bubble.bottom, lessThan(field.center.dy), reason: "arriba de la palabra");
    expect(bubble.left, greaterThanOrEqualTo(8));
  });

  testWidgets('tocar una sugerencia la aplica, oculta la burbuja y el campo sigue con el foco', (t) async {
    await open(t);
    await caret(t, 8);
    await t.tap(find.byKey(const Key('spellSuggest-1')));
    await t.pump();
    expect(h.replaced.single.$2, 'aplicaciones');
    expect(h.replaced.single.$1, h.issues.single);
    expect(find.byKey(const Key('spellBubble')), findsNothing);
    expect(h.focus.hasFocus, isTrue);
    // llega la lista nueva del corrector: sin errores, sigue oculta
    h.issues = const [];
    h.changed.notifyListeners();
    await t.pump();
    expect(find.byKey(const Key('spellBubble')), findsNothing);
  });

  testWidgets('Tab con la burbuja aplica la primera sugerencia; sin burbuja lo recibe el resto', (t) async {
    await open(t);
    await caret(t, 2);
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
    expect(h.replaced, isEmpty);
    expect(h.outerKeys, contains(LogicalKeyboardKey.tab));
    h.outerKeys.clear();
    await caret(t, 8);
    await t.sendKeyEvent(LogicalKeyboardKey.tab);
    await t.pump();
    expect(h.replaced.single.$2, 'aplicación');
    expect(h.outerKeys, isEmpty, reason: 'la burbuja se queda con la tecla');
    expect(find.byKey(const Key('spellBubble')), findsNothing);
  });

  testWidgets('Escape la oculta y vuelve al mover el cursor', (t) async {
    await open(t);
    await caret(t, 8);
    expect(find.byKey(const Key('spellBubble')), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.escape);
    await t.pump();
    expect(find.byKey(const Key('spellBubble')), findsNothing);
    await caret(t, 2);
    await caret(t, 8);
    expect(find.byKey(const Key('spellBubble')), findsOneWidget);
  });

  testWidgets('sin sugerencias muestra el aviso e Ignorar manda la palabra', (t) async {
    h.issues = const [SpellIssue(5, 15, [])];
    await open(t);
    await caret(t, 8);
    expect(find.text('Sin sugerencias'), findsOneWidget);
    expect(find.byKey(const Key('spellSuggest-0')), findsNothing);
    await t.tap(find.byKey(const Key('spellBubbleIgnore')));
    await t.pump();
    expect(h.ignored, ['aplicacion']);
    expect(find.byKey(const Key('spellBubble')), findsNothing);
    expect(h.focus.hasFocus, isTrue);
  });

  testWidgets('se actualiza cuando el corrector entrega la lista nueva', (t) async {
    h.issues = const [];
    await open(t);
    await caret(t, 8);
    expect(find.byKey(const Key('spellBubble')), findsNothing);
    h.issues = const [
      SpellIssue(5, 15, ['aplicación']),
    ];
    h.changed.notifyListeners();
    await t.pump();
    expect(find.byKey(const Key('spellBubble')), findsOneWidget);
  });
}
