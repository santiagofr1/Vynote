import 'package:apuntes/sync/google_auth.dart';
import 'package:apuntes/sync/remote_store.dart';
import 'package:flutter_test/flutter_test.dart';

/// Almacén en memoria que se puede configurar para fallar.
class _Falso implements TokenStore {
  final datos = <String, String>{};
  final borrados = <String>[];
  Object? falloRead;
  Object? falloDelete;
  Object? falloWrite;

  /// Cuántas escrituras fallan antes de empezar a andar (-1 = siempre).
  int fallosWrite = 0;

  @override
  Future<String?> read(String key) async {
    if (falloRead != null) throw falloRead!;
    return datos[key];
  }

  @override
  Future<void> write(String key, String value) async {
    if (falloWrite != null && fallosWrite != 0) {
      if (fallosWrite > 0) fallosWrite--;
      throw falloWrite!;
    }
    datos[key] = value;
  }

  @override
  Future<void> delete(String key) async {
    borrados.add(key);
    if (falloDelete != null) throw falloDelete!;
    datos.remove(key);
  }
}

void main() {
  test('read que tira da null y no borra nada', () async {
    final f = _Falso()..falloRead = Exception('keystore');
    expect(await TolerantTokenStore(f).read('k'), isNull);
    expect(f.borrados, isEmpty);
  });

  test('read normal devuelve el valor', () async {
    final f = _Falso()..datos['k'] = 'v';
    expect(await TolerantTokenStore(f).read('k'), 'v');
  });

  test('write que tira la primera vez borra la clave y reintenta', () async {
    final f = _Falso()
      ..falloWrite = Exception('keystore')
      ..fallosWrite = 1;
    await TolerantTokenStore(f).write('k', 'v');
    expect(f.borrados, ['k']);
    expect(f.datos['k'], 'v');
  });

  test('write que tira siempre termina tirando', () async {
    final f = _Falso()
      ..falloWrite = Exception('keystore')
      ..fallosWrite = -1;
    await expectLater(TolerantTokenStore(f).write('k', 'v'), throwsException);
    expect(f.borrados, ['k']);
  });

  test('write que tira y cuyo delete también tira igual reintenta', () async {
    final f = _Falso()
      ..falloWrite = Exception('keystore')
      ..fallosWrite = 1
      ..falloDelete = Exception('keystore');
    await TolerantTokenStore(f).write('k', 'v');
    expect(f.datos['k'], 'v');
  });

  test('write que tira RemoteException se re-tira sin borrar', () async {
    final f = _Falso()
      ..falloWrite = const RemoteException('sin llavero')
      ..fallosWrite = -1;
    await expectLater(TolerantTokenStore(f).write('k', 'v'), throwsA(isA<RemoteException>()));
    expect(f.borrados, isEmpty);
  });

  test('delete que tira no tira', () async {
    final f = _Falso()..falloDelete = Exception('keystore');
    await TolerantTokenStore(f).delete('k');
    expect(f.borrados, ['k']);
  });

  test('GoogleBackend con un almacén que tira en read: restore da null sin tirar', () async {
    final f = _Falso()..falloRead = Exception('keystore');
    expect(await GoogleBackend(TolerantTokenStore(f)).restore(), isNull);
    expect(f.borrados.where((k) => k.contains('desktop')), isEmpty);
  });
}
