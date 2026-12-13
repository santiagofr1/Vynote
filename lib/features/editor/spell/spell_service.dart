import 'dart:async';
import 'dart:io';
import 'dart:isolate';
import 'dart:ui' show Locale;

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';

import '../../../third_party/hunspell/dictionary.dart';
import '../../../third_party/hunspell/hunspell.dart';
import '../../../third_party/hunspell/text_checker.dart';
import 'native_spell_ffi.dart';

/// Una palabra mal escrita: offsets UTF-16 del texto chequeado, fin exclusivo.
class SpellIssue {
  final int start, end;
  final List<String> suggestions;
  const SpellIssue(this.start, this.end, this.suggestions);

  @override
  bool operator ==(Object other) =>
      other is SpellIssue && other.start == start && other.end == end && listEquals(other.suggestions, suggestions);

  @override
  int get hashCode => Object.hash(start, end, Object.hashAll(suggestions));

  @override
  String toString() => 'SpellIssue($start, $end, $suggestions)';
}

/// Quien dice qué palabras están mal. `null` = no se pudo chequear (o no hay diccionario de ese idioma).
abstract class SpellEngine {
  Future<List<SpellIssue>?> check(String text, String lang);
}

/// El corrector del sistema (Android).
class AndroidSpellEngine implements SpellEngine {
  final _service = DefaultSpellCheckService();

  @override
  Future<List<SpellIssue>?> check(String text, String lang) async {
    try {
      final spans = await _service.fetchSpellCheckSuggestions(Locale(lang), text);
      if (spans == null) return null;
      return [for (final s in spans) SpellIssue(s.range.start, s.range.end, s.suggestions)];
    } catch (_) {
      return null;
    }
  }
}

/// Hunspell (en Rust si está la librería nativa; si no, en Dart puro), con los diccionarios que van junto al ejecutable. Todo el trabajo (leer los diccionarios y
/// chequear) pasa en un isolate de fondo que vive mientras viva el motor, así la interfaz no se traba.
class HunspellSpellEngine implements SpellEngine {
  HunspellSpellEngine({String? dir}) : dir = dir ?? '${File(Platform.resolvedExecutable).parent.path}/data/dictionaries';

  final String dir;

  static const files = {'es': 'es_AR', 'en': 'en_US', 'pt': 'pt_BR'};

  Isolate? _isolate;
  SendPort? _to;
  ReceivePort? _from;
  Future<void>? _starting;
  final _pending = <int, Completer<List<SpellIssue>?>>{};
  int _nextId = 0;
  bool _disposed = false;

  Future<void> _start() async {
    final from = ReceivePort();
    _from = from;
    final ready = Completer<SendPort>();
    from.listen((m) {
      if (m is SendPort) {
        ready.complete(m);
      } else if (m is (int, List<Object?>?)) {
        final (id, raw) = m;
        _pending.remove(id)?.complete(raw == null ? null : [for (final r in raw) _issue(r! as List)]);
      }
    });
    _isolate = await Isolate.spawn(_workerMain, from.sendPort, debugName: 'vynote.hunspell');
    _to = await ready.future;
  }

  static SpellIssue _issue(List r) => SpellIssue(r[0] as int, r[1] as int, (r[2] as List).cast<String>());

  @override
  Future<List<SpellIssue>?> check(String text, String lang) async {
    final file = files[lang];
    if (file == null || _disposed) return null;
    try {
      await (_starting ??= _start());
      if (_disposed) return null;
      final id = _nextId++;
      final c = _pending[id] = Completer<List<SpellIssue>?>();
      _to!.send((id, dir, file, text));
      return await c.future;
    } catch (_) {
      return null;
    }
  }

  /// Cierra el isolate (los pedidos que quedaban colgados responden null).
  void dispose() {
    _disposed = true;
    _isolate?.kill(priority: Isolate.immediate);
    _from?.close();
    for (final c in _pending.values) {
      c.complete(null);
    }
    _pending.clear();
  }

  /// El isolate: carga cada diccionario la primera vez que se lo pide y lo guarda.
  static void _workerMain(SendPort main) {
    final port = ReceivePort();
    main.send(port.sendPort);
    final checkers = <String, HunspellTextChecker?>{};
    port.listen((m) {
      final (int id, String dir, String file, String text) = m as (int, String, String, String);
      final c = checkers.putIfAbsent(file, () {
        try {
          final aff = File('$dir/$file.aff'), dic = File('$dir/$file.dic');
          if (!aff.existsSync() || !dic.existsSync()) return null;
          final affText = aff.readAsStringSync(), dicText = dic.readAsStringSync();
          // el nativo (Rust) ocupa una fracción de la memoria; si no está, el Hunspell de Dart (mismas respuestas)
          final WordSpeller speller =
              NativeSpeller.open(affText, dicText) ??
              Hunspell(HunspellDictionary.parse(affText, dicText));
          return HunspellTextChecker(speller);
        } catch (_) {
          return null;
        }
      });
      if (c == null) {
        main.send((id, null));
        return;
      }
      final out = [
        for (final r in c.checkText(text, maxSuggestions: 4)) [r.start, r.end, r.suggestions],
      ];
      main.send((id, out));
    });
  }
}

/// Reemplaza el motor por uno propio (los tests). Tiene prioridad sobre el de la plataforma.
SpellEngine? spellEngineOverride;

/// Los tests de test/ lo apagan (test/flutter_test_config.dart): ahí el corrector se prueba con un motor falso y no se
/// levanta ni el canal de Android ni un isolate. Los de integration_test usan el motor real.
bool spellEnginePlatformEnabled = true;

SpellEngine? spellEngineForPlatform() {
  if (!spellEnginePlatformEnabled || kIsWeb) return null;
  // por el sistema operativo real (no por `defaultTargetPlatform`, que los tests de la tablet simulada ponen en android)
  if (Platform.isAndroid) return AndroidSpellEngine();
  if (Platform.isLinux || Platform.isWindows) return HunspellSpellEngine();
  return null;
}

SpellEngine? _platformEngine;
bool _platformEngineMade = false;

/// El motor de esta plataforma (uno solo, creado la primera vez), o el de [spellEngineOverride].
SpellEngine? get spellEngine {
  if (spellEngineOverride != null) return spellEngineOverride;
  if (!_platformEngineMade) {
    _platformEngineMade = true;
    _platformEngine = spellEngineForPlatform();
  }
  return _platformEngine;
}

/// La palabra mal escrita que toca [offset] (dentro de [start, end]), o null.
SpellIssue? issueAt(List<SpellIssue> issues, int offset) {
  for (final i in issues) {
    if (offset >= i.start && offset <= i.end) return i;
  }
  return null;
}

/// Acomoda [issues] (de [old]) al texto [now]: los que están antes del cambio quedan, los de después se corren y los
/// que tocan lo editado se descartan.
List<SpellIssue> shiftIssues(List<SpellIssue> issues, String old, String now) {
  var a = 0;
  while (a < old.length && a < now.length && old.codeUnitAt(a) == now.codeUnitAt(a)) {
    a++;
  }
  var b = 0;
  while (b < old.length - a && b < now.length - a && old.codeUnitAt(old.length - 1 - b) == now.codeUnitAt(now.length - 1 - b)) {
    b++;
  }
  final delta = now.length - old.length;
  return [
    for (final i in issues)
      if (i.end <= a)
        i
      else if (i.start >= old.length - b)
        SpellIssue(i.start + delta, i.end + delta, i.suggestions),
  ];
}

/// El chequeo de UN campo: espera a que se deje de escribir, pregunta al motor y guarda las palabras mal escritas.
class SpellChecker extends ChangeNotifier {
  SpellChecker({
    required this.engine,
    required this.lang,
    required this.enabled,
    this.ignore,
    this.debounce = const Duration(milliseconds: 350),
  });

  final SpellEngine? engine;
  final String Function() lang;
  final bool Function() enabled;

  /// Palabras de la lista personal (no se subrayan).
  final Set<String> Function()? ignore;
  final Duration debounce;

  List<SpellIssue> issues = const [];
  Timer? _timer;
  String _text = '';
  bool _disposed = false;

  void schedule(String text) {
    if (issues.isNotEmpty && text != _text) {
      // mientras se espera el chequeo nuevo, los subrayados viejos siguen a sus palabras
      issues = shiftIssues(issues, _text, text);
      notifyListeners();
    }
    _text = text;
    _timer?.cancel();
    if (!enabled() || engine == null) {
      clear();
      return;
    }
    _timer = Timer(debounce, () => _run(text));
  }

  Future<void> _run(String text) async {
    final r = await engine!.check(text, lang());
    if (_disposed || text != _text || !enabled()) return; // el texto cambió mientras se chequeaba
    final skip = ignore?.call() ?? const <String>{};
    final list = r == null
        ? const <SpellIssue>[]
        : [
            for (final i in r)
              if (!skip.contains(text.substring(i.start, i.end).toLowerCase())) i,
          ];
    if (listEquals(list, issues)) return;
    issues = list;
    notifyListeners();
  }

  void clear() {
    _timer?.cancel();
    if (issues.isEmpty) return;
    issues = const [];
    notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _timer?.cancel();
    super.dispose();
  }
}
