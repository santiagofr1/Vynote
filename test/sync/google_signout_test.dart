import 'package:apuntes/sync/google_auth.dart';
import 'package:flutter_test/flutter_test.dart';

/// TokenStore en memoria (no toca el almacenamiento seguro del sistema).
class _Mem implements TokenStore {
  final datos = <String, String>{};
  @override
  Future<String?> read(String key) async => datos[key];
  @override
  Future<void> write(String key, String value) async => datos[key] = value;
  @override
  Future<void> delete(String key) async => datos.remove(key);
}

void main() {
  const kCred = 'opennote.google.desktop.credentials';
  const kMail = 'opennote.google.desktop.account';

  Future<(_Mem, List<String>, GoogleBackend)> armar() async {
    final mem = _Mem()
      ..datos[kCred] = '{"refreshToken":"rt"}'
      ..datos[kMail] = 'a@b.c';
    final revocados = <String>[];
    return (mem, revocados, GoogleBackend(mem, (t) async => revocados.add(t)));
  }

  test('signOut() sin revoke olvida la sesión de este dispositivo pero NO revoca en Google', () async {
    final (mem, revocados, b) = await armar();
    await b.signOut();
    expect(revocados, isEmpty);
    expect(mem.datos.containsKey(kCred), isFalse);
    expect(mem.datos.containsKey(kMail), isFalse);
  });

  test('signOut(revoke: true) revoca el refresh token y borra lo guardado', () async {
    final (mem, revocados, b) = await armar();
    await b.signOut(revoke: true);
    expect(revocados, ['rt']);
    expect(mem.datos.containsKey(kCred), isFalse);
    expect(mem.datos.containsKey(kMail), isFalse);
  });
}
