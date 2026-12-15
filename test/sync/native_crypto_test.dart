import 'dart:convert';
import 'dart:typed_data';

import 'package:apuntes/sync/e2e_crypto.dart';
import 'package:apuntes/sync/native_crypto_ffi.dart';
import 'package:cryptography/cryptography.dart';
import 'package:flutter_test/flutter_test.dart';

/// Argon2id de referencia: el de Dart puro de package:cryptography.
Future<Uint8List> _dartArgon(String pass, Uint8List salt, KdfParams p) async {
  final k = await Argon2id(
    parallelism: p.parallelism,
    memory: p.memoryKiB,
    iterations: p.iterations,
    hashLength: 32,
  ).deriveKeyFromPassword(password: pass, nonce: salt);
  return Uint8List.fromList(await k.extractBytes());
}

Uint8List _bytes(int n, int seed) => Uint8List.fromList([for (var i = 0; i < n; i++) (i * 31 + seed) & 0xFF]);

/// Corre [f] forzando el camino de Dart puro.
Future<T> _enDart<T>(Future<T> Function() f) async {
  NativeCrypto.forceDart = true;
  try {
    return await f();
  } finally {
    NativeCrypto.forceDart = false;
  }
}

void main() {
  setUpAll(() {
    if (!NativeCrypto.available) {
      fail(
        'La librería nativa (native/vynote_native) no está disponible: el build hook no la compiló o no la '
        'empaquetó. Hace falta rustup con el toolchain de native/vynote_native/rust-toolchain.toml.',
      );
    }
  });

  group('Argon2id nativo == Dart', () {
    final frases = ['clave simple', 'contraseña ñandú áéíóú', 'emoji 🔐🦀 y 日本語', ''];
    final params = [KdfParams.fast, const KdfParams(1024, 2, 1), const KdfParams(4096, 3, 2)];
    for (final p in params) {
      for (var i = 0; i < frases.length; i++) {
        test('${p.memoryKiB}/${p.iterations}/${p.parallelism} frase $i', () async {
          final salt = _bytes(16, 7 * i + p.memoryKiB);
          final esperado = await _dartArgon(frases[i], salt, p);
          expect(NativeCrypto.argon2id(frases[i], salt, p), esperado);
          expect(await deriveKey(frases[i], salt, p), esperado);
        });
      }
    }
    test('KdfParams.standard (una vez)', () async {
      final salt = _bytes(16, 99);
      const frase = 'frase estándar ñ 🔑';
      final esperado = await _dartArgon(frase, salt, KdfParams.standard);
      expect(NativeCrypto.argon2id(frase, salt, KdfParams.standard), esperado);
    }, timeout: const Timeout(Duration(minutes: 3)));
  });

  group('XChaCha20-Poly1305', () {
    final algo = Xchacha20.poly1305Aead();
    final key = _bytes(32, 1), nonce = _bytes(24, 2);
    final aad = Uint8List.fromList(utf8.encode('opennote-e2e/1\nnotas/ñandú/cuaderno 🔐.json'));

    test('vector fijo: nativo == package:cryptography byte a byte', () async {
      final plain = Uint8List.fromList(utf8.encode('Texto fijo de prueba para Vynote, con acentos: áéñ.'));
      final box = await algo.encrypt(plain, secretKey: SecretKey(key), nonce: nonce, aad: aad);
      final esperado = Uint8List.fromList([...box.cipherText, ...box.mac.bytes]);
      expect(NativeCrypto.seal(key, nonce, aad, plain), esperado);
      expect(NativeCrypto.open(key, nonce, aad, esperado), plain);
    });

    for (final n in [0, 1, 15, 16, 17, 1000, 65536, (1 << 20) + 7]) {
      test('$n bytes: cruzado nativo/Dart', () async {
        final plain = _bytes(n, n);
        final ruta = 'carpeta/ñ/ü 🔐/$n.bin';
        final vault = Vault(key);

        // Nativo -> Dart.
        final cNativo = await vault.encrypt(ruta, plain);
        expect(cNativo.length, 5 + 24 + n + 16);
        expect(await _enDart(() => vault.decrypt(ruta, cNativo)), plain);

        // Dart -> nativo.
        final cDart = await _enDart(() => vault.encrypt(ruta, plain));
        expect(cDart.length, cNativo.length);
        expect(await vault.decrypt(ruta, cDart), plain);

        // Todo en cada camino.
        expect(await vault.decrypt(ruta, cNativo), plain);
        expect(await _enDart(() => vault.decrypt(ruta, cDart)), plain);
      });
    }

    test('alterar un byte falla en ambos caminos', () async {
      final vault = Vault(key);
      const ruta = 'a/ñ.json';
      final c = await vault.encrypt(ruta, _bytes(100, 3));
      final posiciones = {
        'nonce': 5 + 3,
        'cifrado': 5 + 24 + 10,
        'tag': c.length - 1,
      };
      for (final e in posiciones.entries) {
        final m = Uint8List.fromList(c)..[e.value] ^= 1;
        await expectLater(vault.decrypt(ruta, m), throwsA(isA<CorruptEncryptedException>()), reason: e.key);
        await expectLater(
          _enDart(() => vault.decrypt(ruta, m)),
          throwsA(isA<CorruptEncryptedException>()),
          reason: e.key,
        );
      }
      await expectLater(vault.decrypt('b/ñ.json', c), throwsA(isA<CorruptEncryptedException>()));
      await expectLater(_enDart(() => vault.decrypt('b/ñ.json', c)), throwsA(isA<CorruptEncryptedException>()));
      expect(NativeCrypto.open(key, nonce, aad, Uint8List(16)), isNull);
    });

    test('Vault.create/open: misma clave en ambos caminos', () async {
      final (v1, info) = await Vault.create('frase ñ 🔐', kdf: KdfParams.fast);
      final v2 = await _enDart(() => Vault.open(info, 'frase ñ 🔐'));
      expect(v2.key, v1.key);
    });
  });
}
