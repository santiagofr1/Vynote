import 'package:apuntes/features/editor/spell/spell_service.dart';
import 'package:flutter_test/flutter_test.dart';

/// Motor falso: marca "mal" y cuenta los pedidos; [gate] permite dejar una respuesta colgada.
class FakeEngine implements SpellEngine {
  final calls = <String>[];
  @override
  Future<List<SpellIssue>?> check(String text, String lang) async {
    calls.add(text);
    return [
      for (final m in RegExp('mal').allMatches(text)) SpellIssue(m.start, m.end, const ['bien']),
    ];
  }
}

void main() {
  const ms = Duration(milliseconds: 1);

  testWidgets('espera 350 ms sin escribir antes de preguntar', (t) async {
    final e = FakeEngine();
    final c = SpellChecker(engine: e, lang: () => 'es', enabled: () => true);
    addTearDown(c.dispose);
    expect(c.issues, isEmpty);
    c.schedule('un mal');
    await t.pump(ms * 300);
    expect(e.calls, isEmpty);
    c.schedule('un mal uso'); // sigue escribiendo: se reinicia la espera
    await t.pump(ms * 300);
    expect(e.calls, isEmpty);
    await t.pump(ms * 100);
    expect(e.calls, ['un mal uso']);
    expect(c.issues.single, const SpellIssue(3, 6, ['bien']));
  });

  testWidgets('descarta la respuesta si el texto cambió mientras se chequeaba', (t) async {
    final e = FakeEngine();
    final c = SpellChecker(engine: e, lang: () => 'es', enabled: () => true);
    addTearDown(c.dispose);
    c.schedule('mal');
    await t.pump(ms * 350); // el timer disparó y la respuesta quedó pendiente
    c.schedule('otra cosa'); // cambió antes de que vuelva
    await t.pump();
    expect(c.issues, isEmpty);
    await t.pump(ms * 400);
    expect(c.issues, isEmpty); // el chequeo nuevo no encontró nada
  });

  testWidgets('los subrayados siguen a sus palabras mientras se espera el chequeo', (t) async {
    final e = FakeEngine();
    final c = SpellChecker(engine: e, lang: () => 'es', enabled: () => true);
    addTearDown(c.dispose);
    c.schedule('un mal');
    await t.pump(ms * 400);
    expect(c.issues.single.start, 3);
    c.schedule('hola un mal'); // se escribió antes: la palabra se corre
    expect(c.issues.single.start, 8);
    c.schedule('hola un mXal'); // se tocó la palabra: se descarta hasta el chequeo nuevo
    expect(c.issues, isEmpty);
    await t.pump(ms * 400);
  });

  testWidgets('apagado o sin motor: nada y sin pedidos', (t) async {
    final e = FakeEngine();
    var on = false;
    final c = SpellChecker(engine: e, lang: () => 'es', enabled: () => on);
    addTearDown(c.dispose);
    c.schedule('mal');
    await t.pump(ms * 500);
    expect(e.calls, isEmpty);
    expect(c.issues, isEmpty);
    on = true;
    c.schedule('mal');
    await t.pump(ms * 400);
    expect(c.issues, hasLength(1));
    on = false;
    c.schedule('mal'); // se apagó con subrayados puestos: se limpian
    expect(c.issues, isEmpty);
    final sin = SpellChecker(engine: null, lang: () => 'es', enabled: () => true);
    sin.schedule('mal');
    await t.pump(ms * 500);
    expect(sin.issues, isEmpty);
    sin.dispose();
  });

  testWidgets('la lista personal no se subraya', (t) async {
    final c = SpellChecker(engine: FakeEngine(), lang: () => 'es', enabled: () => true, ignore: () => {'mal'});
    addTearDown(c.dispose);
    c.schedule('mal y mal');
    await t.pump(ms * 400);
    expect(c.issues, isEmpty);
  });

  test('issueAt incluye el borde de la palabra', () {
    const l = [SpellIssue(2, 5, []), SpellIssue(8, 10, [])];
    expect(issueAt(l, 2), l[0]);
    expect(issueAt(l, 5), l[0]);
    expect(issueAt(l, 6), isNull);
    expect(issueAt(l, 9), l[1]);
  });
}
