import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:apuntes/features/editor/spell/native_spell_ffi.dart';
import 'package:apuntes/features/editor/spell/spell_service.dart';
import 'package:apuntes/third_party/hunspell/dictionary.dart';
import 'package:apuntes/third_party/hunspell/hunspell.dart';
import 'package:apuntes/third_party/hunspell/text_checker.dart';
import 'package:flutter_test/flutter_test.dart';

/// El corrector nativo (Rust, `spellbook`) tiene que contestar lo mismo que el Hunspell de Dart con los diccionarios
/// que lleva la app. Diferencias conocidas (en es_AR no hay ninguna): nombres propios en MAYÚSCULAS (MCCAIN, D'ÁVILA),
/// que Dart marca y el nativo acepta (lo correcto en Hunspell), y abreviaturas con punto ("semi."), que en la app no
/// llegan nunca al corrector (el punto no es parte de la palabra al partir el texto).
void main() {
  final aff = <String, String>{}, dic = <String, String>{};
  for (final l in ['es_AR', 'en_US', 'pt_BR']) {
    aff[l] = File('assets/dictionaries/$l.aff').readAsStringSync();
    dic[l] = File('assets/dictionaries/$l.dic').readAsStringSync();
  }

  /// Palabras del diccionario (y en mayúscula inicial, todo mayúsculas y con una letra de menos).
  List<String> sample(String l, int n) {
    final r = Random(7);
    final stems = [
      for (final line in dic[l]!.split('\n').skip(1))
        if (line.trim().isNotEmpty) line.split('/').first.trim(),
    ]..shuffle(r);
    final out = <String>[];
    for (final w in stems.take(n)) {
      if (w.isEmpty || w.contains(' ')) continue;
      out
        ..add(w)
        ..add(w[0].toUpperCase() + w.substring(1))
        ..add(w.toUpperCase());
      if (w.length > 3) {
        final i = r.nextInt(w.length);
        out.add(w.substring(0, i) + w.substring(i + 1));
      }
    }
    return out
      ..addAll(['aplicacion', 'aplicación', 'e-mail', 'co-operativo', 'día-a-día', 'hola-mundo', "don't", '', 'x']);
  }

  for (final l in ['es_AR', 'en_US', 'pt_BR']) {
    test('$l: el nativo marca lo mismo que el Hunspell de Dart', () {
      final n = NativeSpeller.open(aff[l]!, dic[l]!);
      expect(n, isNotNull, reason: 'la librería nativa no está (¿compiló el hook?)');
      addTearDown(n!.dispose);
      final d = Hunspell(HunspellDictionary.parse(aff[l]!, dic[l]!));
      expect(n.wordChars, d.wordChars);
      final distintas = <String>[];
      for (final w in sample(l, 1500)) {
        if (n.misspelledParts(w).toString() != d.misspelledParts(w).toString()) distintas.add(w);
      }
      if (l == 'es_AR') expect(distintas, isEmpty);
      expect(distintas.where((w) => w != w.toUpperCase() && !w.contains('.')), isEmpty, reason: '$distintas');
      expect(distintas.length, lessThan(10), reason: '$distintas');
    });
  }

  test('sugerencias: la buena primero, a lo sumo max, y sin palabra no sugiere nada raro', () {
    final n = NativeSpeller.open(aff['es_AR']!, dic['es_AR']!)!;
    addTearDown(n.dispose);
    expect(n.suggest('aplicacion', max: 4).first, 'aplicación');
    expect(n.suggest('cuadreno', max: 2), hasLength(lessThanOrEqualTo(2)));
    expect(n.suggest('cuadreno', max: 2).first, 'cuaderno');
    expect(n.suggest('casa', max: 0), isEmpty);
    // muchas sugerencias: el búfer se agranda solo
    expect(n.suggest('a', max: 200), isNotEmpty);
  });

  test('reglas del .aff: WORDCHARS y si se parten las palabras con guion', () {
    expect(NativeSpeller.affWordRules('SET UTF-8\nWORDCHARS 0123\n'), ('0123', true));
    expect(NativeSpeller.affWordRules('BREAK 2\nBREAK ^ex-\nBREAK -chave\$\n'), ('', false));
    expect(NativeSpeller.affWordRules('BREAK 2\nBREAK -\nBREAK ^-\n'), ('', true));
    for (final l in ['es_AR', 'en_US', 'pt_BR']) {
      final d = HunspellDictionary.parse(aff[l]!, dic[l]!);
      expect(NativeSpeller.affWordRules(aff[l]!), (d.wordChars, d.breakPatterns.contains('-')), reason: l);
    }
  });

  test('un diccionario roto o liberado no tira la app', () {
    expect(NativeSpeller.open('SET UTF-8\n', 'esto no es un .dic'), anyOf(isNull, isA<NativeSpeller>()));
    final n = NativeSpeller.open(aff['es_AR']!, dic['es_AR']!)!;
    n.dispose();
    n.dispose();
    expect(() => n.misspelledParts('hola'), throwsStateError);
  });

  test('el motor de la PC con los diccionarios reales corrige un texto (usa el nativo)', () async {
    final e = HunspellSpellEngine(dir: 'assets/dictionaries');
    addTearDown(e.dispose);
    final r = (await e.check('una aplicacion de notas', 'es'))!;
    expect(r, hasLength(1));
    expect((r.single.start, r.single.end), (4, 14));
    expect(r.single.suggestions.first, 'aplicación');
  });

  test('el chequeo de textos anda igual con el de Dart (el que queda si falta la librería)', () {
    final c = HunspellTextChecker(Hunspell(HunspellDictionary.parse(aff['es_AR']!, dic['es_AR']!)));
    final r = c.checkText('una aplicacion de notas', maxSuggestions: 3);
    expect(r.single.start, 4);
    expect(r.single.suggestions.first, 'aplicación');
  });

  test('los diccionarios van como assets de la app y el motor los lee de ahí', () async {
    TestWidgetsFlutterBinding.ensureInitialized();
    for (final f in HunspellSpellEngine.files.values) {
      final d = await assetDictionary(f);
      expect(d, isNotNull, reason: f);
      expect(d!.$1.length, File('assets/dictionaries/$f.aff').lengthSync());
      expect(d.$2.length, File('assets/dictionaries/$f.dic').lengthSync());
    }
    expect(await assetDictionary('xx_XX'), isNull);
    final e = HunspellSpellEngine(); // el de siempre: de los assets
    addTearDown(e.dispose);
    expect((await e.check('una aplicacion', 'es'))!.single.suggestions.first, 'aplicación');
  });

  test('sin el de Dart (Android): si el nativo no puede, da null y se usa el de respaldo', () async {
    // un diccionario que el nativo no lee (no es UTF-8): sin el de Dart no hay corrector para ese idioma
    final roto = HunspellSpellEngine(
      loader: (_) async => (Uint8List.fromList([0xff, 0xfe]), Uint8List.fromList([0xff])),
      allowDart: false,
    );
    addTearDown(roto.dispose);
    expect(await roto.check('hola', 'es'), isNull);
    final f = FallbackSpellEngine(roto, _Fijo());
    expect((await f.check('hola', 'es'))!.single.suggestions, ['respaldo']);
    // y si el primero contesta, el de respaldo no se usa
    final bueno = HunspellSpellEngine(dir: 'assets/dictionaries', allowDart: false);
    addTearDown(bueno.dispose);
    expect((await FallbackSpellEngine(bueno, _Fijo()).check('una aplicacion', 'es'))!.single.suggestions.first, 'aplicación');
  });
}

class _Fijo implements SpellEngine {
  @override
  Future<List<SpellIssue>?> check(String text, String lang) async => [const SpellIssue(0, 1, ['respaldo'])];

}
