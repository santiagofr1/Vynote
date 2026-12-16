import 'dart:io';
import 'dart:typed_data';

import 'package:apuntes/data/font_library.dart';
import 'package:apuntes/data/storage.dart';
import 'package:apuntes/data/sync_paths.dart';
import 'package:apuntes/sync/sync_engine.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_remote_store.dart';

/// Biblioteca de fuentes importadas (`fonts/` en la carpeta de datos) y su sincronización.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  final lib = FontLibrary.instance;
  Uint8List font(String f) => File('assets/fonts/$f').readAsBytesSync();
  final idRe = RegExp(r'^u-[0-9a-f]{16}\.ttf$');
  List<String> files() =>
      Directory('${root.path}/fonts').existsSync() ? [for (final f in Directory('${root.path}/fonts').listSync()) f.uri.pathSegments.last] : [];

  setUp(() async {
    root = await Directory.systemTemp.createTemp('apuntes_font');
    await lib.init(root);
  });
  tearDown(() => root.delete(recursive: true));

  test('importar una fuente: archivo con el hash en el nombre, nombre de la familia y aparece en la lista', () async {
    final f = await lib.importBytes(font('Lora-Regular.ttf'));
    expect(f.name, 'Lora');
    expect(f.id, matches(RegExp(r'^u-[0-9a-f]{16}$')));
    expect(f.fileName, '${f.id}.ttf');
    expect(files(), [f.fileName]);
    expect(files().single, matches(idRe));
    expect(File('${root.path}/fonts/${f.fileName}').readAsBytesSync(), font('Lora-Regular.ttf'));
    expect(lib.userFonts.map((x) => x.id), [f.id]);
    expect(lib.isAvailable(f.id), isTrue);
    expect(lib.isAvailable('serif'), isTrue);
    expect(lib.isAvailable('u-ffffffffffffffff'), isFalse);
  });

  test('la misma fuente dos veces da el mismo id y un solo archivo; la lista va por nombre', () async {
    final a = await lib.importBytes(font('Lora-Regular.ttf')), b = await lib.importBytes(font('Lora-Regular.ttf'));
    expect(b.id, a.id);
    expect(files(), hasLength(1));
    await lib.importBytes(font('Caveat-Regular.ttf'));
    await lib.importBytes(font('JetBrainsMono-Regular.ttf'));
    expect(lib.userFonts.map((x) => x.name), ['Caveat', 'JetBrains Mono', 'Lora']);
  });

  test('un archivo que no es fuente se rechaza sin escribir nada', () async {
    await expectLater(lib.importBytes(Uint8List.fromList(List.generate(300, (i) => i % 200))), throwsA(isA<FontImportException>()));
    await expectLater(lib.importBytes(Uint8List(0)), throwsA(isA<FontImportException>()));
    final woff = Uint8List.fromList([...'wOFF'.codeUnits, ...List.filled(40, 1)]);
    await expectLater(lib.importBytes(woff), throwsA(isA<FontImportException>()));
    expect(files(), isEmpty);
    expect(lib.userFonts, isEmpty);
  });

  test('borrar saca el archivo y la fuente de la lista', () async {
    final f = await lib.importBytes(font('Lora-Regular.ttf'));
    var avisos = 0;
    void on() => avisos++;
    lib.addListener(on);
    await lib.delete(f.id);
    lib.removeListener(on);
    expect(avisos, 1);
    expect(files(), isEmpty);
    expect(lib.userFonts, isEmpty);
    expect(lib.isAvailable(f.id), isFalse);
  });

  test('refresh levanta un archivo copiado a mano, saca el borrado a mano e ignora nombres que no son de fuente', () async {
    final f = await lib.importBytes(font('Lora-Regular.ttf'));
    final dir = Directory('${root.path}/fonts');
    // copiado a mano (como lo deja la sync): hay que levantarlo
    final bytes = font('Caveat-Regular.ttf');
    await lib.delete(f.id);
    await File('${dir.path}/u-0123456789abcdef.ttf').writeAsBytes(bytes);
    await File('${dir.path}/foo.ttf').writeAsBytes(bytes); // nombre que no corresponde
    await File('${dir.path}/u-aaaaaaaaaaaaaaaa.ttf.tmp').writeAsBytes(bytes);
    await File('${dir.path}/u-bbbbbbbbbbbbbbbb.ttf').writeAsBytes([1, 2, 3, 4]); // roto: se saltea, no se borra
    await lib.refresh();
    expect(lib.userFonts.map((x) => x.id), ['u-0123456789abcdef']);
    expect(lib.userFonts.single.name, 'Caveat');
    expect(File('${dir.path}/u-bbbbbbbbbbbbbbbb.ttf').existsSync(), isTrue);
    // borrado a mano: sale de la lista
    File('${dir.path}/u-0123456789abcdef.ttf').deleteSync();
    await lib.refresh();
    expect(lib.userFonts, isEmpty);
  });

  test('init con otra carpeta vacía el mapa', () async {
    await lib.importBytes(font('Lora-Regular.ttf'));
    final other = await Directory.systemTemp.createTemp('apuntes_font2');
    addTearDown(() => other.delete(recursive: true));
    await lib.init(other);
    expect(lib.userFonts, isEmpty);
  });

  group('sync', () {
    test('syncKind de fonts/', () {
      expect(syncKind('fonts/u-0123456789abcdef.ttf'), SyncKind.font);
      expect(syncKind('fonts/u-0123456789abcdef.otf'), SyncKind.font);
      expect(fontPath('u-0123456789abcdef.ttf'), 'fonts/u-0123456789abcdef.ttf');
      expect(syncKind('fonts/u-0123456789abcdef.ttc'), isNull);
      expect(syncKind('fonts/foo.ttf'), isNull);
      expect(syncKind('fonts/../index.json'), isNull);
      expect(syncKind('fonts/u-0123456789abcdef.ttf.tmp'), isNull);
      expect(syncKind('fonts/x/u-0123456789abcdef.ttf'), isNull);
      expect(syncKind('fonts/U-0123456789ABCDEF.ttf'), isNull);
    });

    test('una fuente importada sube a la nube y baja a otro dispositivo, donde refresh la levanta', () async {
      const opts = StorageOptions(isolates: false);
      final a = Storage(root: root, options: opts);
      await a.init();
      final f = await lib.importBytes(font('Lora-Regular.ttf'));
      final r = FakeRemoteStore();
      final rep = await SyncEngine(a, r, account: 'a@b.c').sync();
      expect(rep.errors, isEmpty, reason: rep.toString());
      expect(r.has(fontPath(f.fileName)), isTrue);
      expect(r.bytesOf(fontPath(f.fileName)), font('Lora-Regular.ttf'));

      final d2 = await Directory.systemTemp.createTemp('apuntes_font_b');
      addTearDown(() => d2.delete(recursive: true));
      final b = Storage(root: d2, options: opts);
      await b.init();
      await lib.init(d2);
      expect(lib.userFonts, isEmpty);
      final rep2 = await SyncEngine(b, r, account: 'a@b.c').sync();
      expect(rep2.errors, isEmpty, reason: rep2.toString());
      expect(File('${d2.path}/fonts/${f.fileName}').existsSync(), isTrue);
      await lib.refresh();
      expect(lib.userFonts.map((x) => x.id), [f.id]);
    });
  });
}
