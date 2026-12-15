import 'package:apuntes/features/editor/spell/spell_service.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late HunspellSpellEngine engine;
  setUpAll(() => engine = HunspellSpellEngine(dir: 'assets/dictionaries'));
  tearDownAll(() => engine.dispose());

  test('español: "aplicacion" sin tilde se marca y se sugiere "aplicación"', () async {
    final r = await engine.check('aplicacion', 'es');
    expect(r, hasLength(1));
    expect((r![0].start, r[0].end), (0, 10));
    expect(r[0].suggestions, contains('aplicación'));
  });

  test('español: voseo y plurales bien escritos no dan problemas', () async {
    expect(await engine.check('tenés cuadernos', 'es'), isEmpty);
  });

  test('los offsets son del texto pedido', () async {
    final r = await engine.check('una aplicacion nueva', 'es');
    expect((r!.single.start, r.single.end), (4, 14));
  });

  test('portugués e inglés', () async {
    expect((await engine.check('aplicaçao', 'pt'))!.single.suggestions, contains('aplicação'));
    expect((await engine.check('recieve', 'en'))!.single.suggestions, contains('receive'));
  });

  test('un idioma sin diccionario da null', () async {
    expect(await engine.check('bonjour', 'fr'), isNull);
  });

  test('si faltan los archivos del diccionario da null y no tira', () async {
    final e = HunspellSpellEngine(dir: 'no_existe');
    expect(await e.check('hola', 'es'), isNull);
    e.dispose();
  });
}
