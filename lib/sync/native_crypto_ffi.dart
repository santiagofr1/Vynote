import 'dart:convert';
import 'dart:ffi';
import 'dart:typed_data';

import 'package:ffi/ffi.dart';

import 'e2e_crypto.dart' show KdfParams;

/// Bindings al crate de Rust `native/vynote_crypto` (compilado por `hook/build.dart`).
/// El id del asset es `package:apuntes/sync/native_crypto_ffi.dart`, el mismo que arma el hook.
@Native<Int32 Function(Pointer<Uint8>, Pointer<Uint8>, Pointer<Uint8>, UintPtr, Pointer<Uint8>, UintPtr, Pointer<Uint8>)>(
  symbol: 'vc_xchacha_seal',
)
external int _seal(
  Pointer<Uint8> key,
  Pointer<Uint8> nonce,
  Pointer<Uint8> aad,
  int aadLen,
  Pointer<Uint8> plain,
  int plainLen,
  Pointer<Uint8> out,
);

@Native<Int32 Function(Pointer<Uint8>, Pointer<Uint8>, Pointer<Uint8>, UintPtr, Pointer<Uint8>, UintPtr, Pointer<Uint8>)>(
  symbol: 'vc_xchacha_open',
)
external int _open(
  Pointer<Uint8> key,
  Pointer<Uint8> nonce,
  Pointer<Uint8> aad,
  int aadLen,
  Pointer<Uint8> data,
  int dataLen,
  Pointer<Uint8> out,
);

@Native<
  Int32 Function(Pointer<Uint8>, UintPtr, Pointer<Uint8>, UintPtr, Uint32, Uint32, Uint32, Pointer<Uint8>, UintPtr)
>(symbol: 'vc_argon2id')
external int _argon2id(
  Pointer<Uint8> pass,
  int passLen,
  Pointer<Uint8> salt,
  int saltLen,
  int mKiB,
  int t,
  int p,
  Pointer<Uint8> out,
  int outLen,
);

/// Cifrado nativo (Rust): XChaCha20-Poly1305 y Argon2id, byte a byte igual que `package:cryptography`.
class NativeCrypto {
  NativeCrypto._();

  /// Para los tests: si es true, [available] da false y todo el código usa el camino de Dart puro.
  /// (Es por isolate: no hace falta en los que corren con [Isolate.run] desde un test, porque
  /// `Vault`/`deriveKey` lo leen en el isolate que los llama.)
  static bool forceDart = false;

  static bool? _probe;

  /// ¿Está la librería nativa? Prueba una vez con un cifrado de 0 bytes; si falta el asset o el símbolo
  /// (p. ej. un build sin el hook) queda en false y se usa Dart puro.
  static bool get available {
    if (forceDart) return false;
    return _probe ??= _tryProbe();
  }

  static bool _tryProbe() {
    try {
      seal(Uint8List(32), Uint8List(24), Uint8List(0), Uint8List(0));
      return true;
    } on ArgumentError {
      return false;
    } on Error {
      return false;
    } on Exception {
      return false;
    }
  }

  static Pointer<Uint8> _alloc(Uint8List data) {
    final p = malloc<Uint8>(data.isEmpty ? 1 : data.length);
    if (data.isNotEmpty) p.asTypedList(data.length).setAll(0, data);
    return p;
  }

  static void _wipeFree(Pointer<Uint8> p, int len) {
    if (len > 0) p.asTypedList(len).fillRange(0, len, 0);
    malloc.free(p);
  }

  /// Cifra [plain]: devuelve texto cifrado + etiqueta (largo `plain.length + 16`).
  static Uint8List seal(Uint8List key, Uint8List nonce, Uint8List aad, Uint8List plain) {
    if (key.length != 32 || nonce.length != 24) throw ArgumentError('clave de 32 bytes y nonce de 24');
    final k = _alloc(key), n = _alloc(nonce), a = _alloc(aad), p = _alloc(plain);
    final out = malloc<Uint8>(plain.length + 16);
    try {
      final r = _seal(k, n, a, aad.length, p, plain.length, out);
      if (r != 0) throw StateError('vc_xchacha_seal falló ($r)');
      return Uint8List.fromList(out.asTypedList(plain.length + 16));
    } finally {
      _wipeFree(k, key.length);
      malloc.free(n);
      malloc.free(a);
      _wipeFree(p, plain.length);
      malloc.free(out);
    }
  }

  /// Descifra [data] (cifrado + etiqueta). null si la autenticación falla (alterado / otra clave / otra ruta).
  static Uint8List? open(Uint8List key, Uint8List nonce, Uint8List aad, Uint8List data) {
    if (key.length != 32 || nonce.length != 24 || data.length < 16) throw ArgumentError('argumentos inválidos');
    final k = _alloc(key), n = _alloc(nonce), a = _alloc(aad), d = _alloc(data);
    final outLen = data.length - 16;
    final out = malloc<Uint8>(outLen == 0 ? 1 : outLen);
    try {
      final r = _open(k, n, a, aad.length, d, data.length, out);
      if (r == 1) return null;
      if (r != 0) throw StateError('vc_xchacha_open falló ($r)');
      return Uint8List.fromList(out.asTypedList(outLen));
    } finally {
      _wipeFree(k, key.length);
      malloc.free(n);
      malloc.free(a);
      malloc.free(d);
      _wipeFree(out, outLen);
    }
  }

  /// Argon2id de 32 bytes sobre la frase (en UTF-8) y la sal.
  static Uint8List argon2id(String pass, Uint8List salt, KdfParams p) {
    final pw = Uint8List.fromList(utf8.encode(pass));
    final pp = _alloc(pw), sp = _alloc(salt);
    final out = malloc<Uint8>(32);
    try {
      final r = _argon2id(pp, pw.length, sp, salt.length, p.memoryKiB, p.iterations, p.parallelism, out, 32);
      if (r != 0) throw StateError('vc_argon2id falló ($r)');
      return Uint8List.fromList(out.asTypedList(32));
    } finally {
      _wipeFree(pp, pw.length);
      malloc.free(sp);
      _wipeFree(out, 32);
      pw.fillRange(0, pw.length, 0);
    }
  }
}
