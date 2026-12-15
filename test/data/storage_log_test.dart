import 'dart:async';
import 'dart:io';

import 'package:apuntes/data/storage.dart';
import 'package:flutter_test/flutter_test.dart';

final logs = <String>[];

/// Log sale por `debugPrintSynchronously` (que termina en `print`): se captura con la zona.
Future<T> _capturando<T>(Future<T> Function() f) =>
    runZoned(f, zoneSpecification: ZoneSpecification(print: (_, _, _, line) => logs.add(line)));

void main() {
  late Directory root;
  late Storage store;
  setUp(() async {
    logs.clear();
    root = Directory.systemTemp.createTempSync('apuntes_log');
    store = Storage(root: root, options: const StorageOptions(isolates: false));
    await store.init();
    if (store.indexFile.existsSync()) store.indexFile.deleteSync();
    logs.clear();
  });
  tearDown(() {
    root.deleteSync(recursive: true);
  });

  test('un index.json roto deja un aviso en el registro', () async {
    store.indexFile.writeAsStringSync('{roto');
    await _capturando(() => store.loadIndex());
    expect(logs.any((l) => l.contains('[Vynote/storage] W') && l.contains('index.json')), isTrue, reason: '$logs');
  });

  test('sin index.json no hay ningún aviso de storage', () async {
    await _capturando(() => store.loadIndex());
    expect(logs.where((l) => l.contains('[Vynote/storage] W')), isEmpty);
  });
}
