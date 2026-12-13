import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import '../../../third_party/hunspell/text_checker.dart' show WordSpeller;

/// Bindings al crate de Rust `native/vynote_spell` (compilado por `hook/build.dart`, solo para Linux y Windows).
/// El id del asset es `package:apuntes/features/editor/spell/native_spell_ffi.dart`, el mismo que arma el hook.
@Native<Pointer<Void> Function(Pointer<Uint8>, UintPtr, Pointer<Uint8>, UintPtr)>(symbol: 'vs_open')
external Pointer<Void> _open(Pointer<Uint8> aff, int affLen, Pointer<Uint8> dic, int dicLen);

@Native<Void Function(Pointer<Void>)>(symbol: 'vs_free')
external void _free(Pointer<Void> d);

@Native<Int32 Function(Pointer<Void>, Pointer<Uint8>, UintPtr)>(symbol: 'vs_check')
external int _check(Pointer<Void> d, Pointer<Uint8> w, int len);

@Native<IntPtr Function(Pointer<Void>, Pointer<Uint8>, UintPtr, UintPtr, Pointer<Uint8>, UintPtr)>(symbol: 'vs_suggest')
external int _suggest(Pointer<Void> d, Pointer<Uint8> w, int len, int max, Pointer<Uint8> out, int cap);

/// Un diccionario de Hunspell cargado en Rust (`spellbook`): las mismas respuestas que el Hunspell de Dart con una
/// fracción de la memoria (es_AR: ~4 MB contra ~60 MB; pt_BR: ~17 MB contra ~170 MB). Se libera con [dispose].
class NativeSpeller implements WordSpeller {
  NativeSpeller._(this._d, this.wordChars, this._splitsHyphens);

  final Pointer<Void> _d;
  final bool _splitsHyphens;
  bool _disposed = false;

  @override
  final String wordChars;

  /// Carga el diccionario ([aff] y [dic] son los textos de los archivos). null si no está la librería nativa (un build
  /// sin el hook) o si no se pudo leer el diccionario.
  static NativeSpeller? open(String aff, String dic) => openBytes(utf8.encode(aff), utf8.encode(dic));

  /// Como [open], con los archivos tal cual (UTF-8): así no hay que decodificarlos y volver a codificarlos.
  static NativeSpeller? openBytes(Uint8List aff, Uint8List dic) {
    final Pointer<Void> d;
    try {
      d = _withBytes(aff, (a, an) => _withBytes(dic, (b, bn) => _open(a, an, b, bn)));
    } on ArgumentError {
      return null; // falta el asset o el símbolo
    }
    if (d == nullptr) return null;
    final (wordChars, splitsHyphens) = affWordRules(utf8.decode(aff, allowMalformed: true));
    return NativeSpeller._(d, wordChars, splitsHyphens);
  }

  /// `WORDCHARS` del .aff y si las palabras con guion se chequean por partes: como en el Hunspell de Dart, sí cuando
  /// no hay `BREAK` (los de siempre incluyen "-") o cuando uno de los `BREAK` es "-" solo.
  static (String, bool) affWordRules(String aff) {
    var wordChars = '';
    final breaks = <String>[];
    var sawBreak = false;
    for (final line in const LineSplitter().convert(aff)) {
      final p = line.trim().split(RegExp(r'\s+'));
      if (p.length < 2) continue;
      if (p[0] == 'WORDCHARS') wordChars = p[1];
      if (p[0] == 'BREAK') {
        if (!sawBreak) {
          sawBreak = true; // la primera es la cabecera con la cantidad
          continue;
        }
        breaks.add(p[1]);
      }
    }
    return (wordChars, !sawBreak || breaks.contains('-'));
  }

  bool check(String word) {
    if (_disposed) throw StateError('diccionario liberado');
    return _withUtf8(word, (w, n) => _check(_d, w, n)) != 0; // -1 (datos raros): no se marca
  }

  @override
  List<(int, int)> misspelledParts(String word) {
    if (check(word)) return const [];
    if (!_splitsHyphens || !word.contains('-')) return [(0, word.length)];
    final bad = <(int, int)>[];
    var start = 0;
    while (start <= word.length) {
      var end = word.indexOf('-', start);
      if (end < 0) end = word.length;
      if (end > start && !check(word.substring(start, end))) bad.add((start, end));
      start = end + 1;
    }
    return bad.isEmpty ? [(0, word.length)] : bad;
  }

  @override
  List<String> suggest(String word, {int max = 5}) {
    if (_disposed) throw StateError('diccionario liberado');
    if (max <= 0) return const [];
    return _withUtf8(word, (w, n) {
      var cap = 256;
      for (;;) {
        final out = malloc<Uint8>(cap);
        try {
          final len = _suggest(_d, w, n, max, out, cap);
          if (len < 0) return const <String>[];
          if (len > cap) {
            cap = len;
            continue;
          }
          if (len == 0) return const <String>[];
          return utf8.decode(out.asTypedList(len)).split('\n');
        } finally {
          malloc.free(out);
        }
      }
    });
  }

  void dispose() {
    if (_disposed) return;
    _disposed = true;
    _free(_d);
  }
}

/// Llama a [f] con [s] en UTF-8 en memoria nativa (puntero y largo) y la libera después.
T _withUtf8<T>(String s, T Function(Pointer<Uint8> p, int n) f) => _withBytes(utf8.encode(s), f);

/// Llama a [f] con [b] copiado a memoria nativa (puntero y largo) y la libera después.
T _withBytes<T>(Uint8List b, T Function(Pointer<Uint8> p, int n) f) {
  final p = malloc<Uint8>(b.isEmpty ? 1 : b.length);
  try {
    p.asTypedList(b.length).setAll(0, b);
    return f(p, b.length);
  } finally {
    malloc.free(p);
  }
}
