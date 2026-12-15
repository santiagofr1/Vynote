import 'dart:io';
import 'dart:ui' as ui;

import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/data/storage.dart';
import 'package:apuntes/io/import_file.dart';
import 'package:apuntes/io/vynote_file.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:pdf/widgets.dart' as pw;

/// Sin isolates: Isolate.run no anda dentro del reloj falso de los tests de widgets.
const _opts = StorageOptions(isolates: false);

Uint8List _b(String s) => Uint8List.fromList(s.codeUnits);

/// Un PNG de [w]x[h] píxeles generado con dart:ui.
Future<Uint8List> _png(int w, int h) async {
  final rec = ui.PictureRecorder();
  ui.Canvas(rec).drawRect(ui.Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), ui.Paint()..color = const ui.Color(0xFF2266AA));
  final img = await rec.endRecording().toImage(w, h);
  final data = (await img.toByteData(format: ui.ImageByteFormat.png))!;
  img.dispose();
  return data.buffer.asUint8List();
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory root;
  late Storage store;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('apuntes_impfile');
    TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger.setMockMethodCallHandler(
      const MethodChannel('plugins.flutter.io/path_provider'),
      (_) async => root.path,
    );
    store = Storage(root: root, options: _opts);
    await store.init();
  });
  tearDown(() async {
    await Storage.settleWrites();
    await root.delete(recursive: true);
  });

  Future<List<String>> listDir(String d) async {
    final dir = Directory('${root.path}/$d');
    return await dir.exists() ? [for (final e in dir.listSync()) e.path.split('/').last] : [];
  }

  group('sniffImport', () {
    test('reconoce cada formato por el contenido', () async {
      expect(sniffImport(_b('%PDF-1.7\n...')), ImportKind.pdf);
      expect(sniffImport(_b('basura\n\n%PDF-1.4 resto')), ImportKind.pdf, reason: 'basura antes del %PDF-');
      expect(sniffImport(await _png(4, 4)), ImportKind.png);
      expect(sniffImport(Uint8List.fromList([0xFF, 0xD8, 0xFF, 0xE0, 0, 0])), ImportKind.jpg);
      expect(sniffImport(Uint8List.fromList([0x50, 0x4B, 0x03, 0x04, 0, 0])), ImportKind.vynote);
    });

    test('lo demás no es soportado', () {
      expect(sniffImport(_b('hola, soy texto plano')), isNull);
      expect(sniffImport(Uint8List(0)), isNull);
      expect(sniffImport(_b('esto es un foto.png que en realidad es texto')), isNull);
      expect(sniffImport(Uint8List.fromList([...List.filled(1100, 0x41), ..._b('%PDF-1.4')])), isNull,
          reason: 'el %PDF- pasa del byte 1024');
    });
  });

  group('importFileAsNotebook', () {
    test('una imagen PNG: un cuaderno de una hoja con la imagen centrada y entera', () async {
      final bytes = await _png(400, 200);
      final nb = await importFileAsNotebook(store, bytes, 'foto.PNG', taken: {'foto'}, folder: 'carp');
      expect(nb.name, uniqueName('foto', {'foto'}));
      expect(nb.name, isNot('foto'));
      expect(nb.folder, 'carp');
      final doc = await store.loadNotebook(nb);
      expect(doc.sheetCount, 1);
      expect(doc.sheets.single.title, '');
      final its = doc.items.values.toList();
      expect(its.length, 1);
      final it = its.single;
      expect(it.type, 'image');
      expect(it.w, closeTo(kW, .01));
      expect(it.h, closeTo(kW / 2, .01));
      expect(it.x, closeTo(0, .01));
      expect(it.y, closeTo((kSheetH - it.h) / 2, .01));
      expect(store.media(it.file!).existsSync(), isTrue);
      expect(await listDir('media'), [it.file]);
    });

    test('una imagen muy alta entra por el alto', () async {
      final nb = await importFileAsNotebook(store, await _png(100, 1000), 'alta.png', taken: {});
      final it = (await store.loadNotebook(nb)).items.values.single;
      expect(it.h, closeTo(kSheetH, .01));
      expect(it.w, lessThan(kW));
      expect(it.x, closeTo((kW - it.w) / 2, .01));
      expect(it.y, closeTo(0, .01));
    });

    test('sin nombre usable queda "Cuaderno"', () async {
      final nb = await importFileAsNotebook(store, await _png(8, 8), '.png', taken: {});
      expect(nb.name, 'Cuaderno');
    });

    test('un PDF: una hoja sin título por página, en orden', () async {
      final pdfBytes = await (() async {
        final d = pw.Document();
        for (var i = 0; i < 3; i++) {
          d.addPage(pw.Page(build: (_) => pw.Text('Pagina $i')));
        }
        return Uint8List.fromList(await d.save());
      })();
      final seen = <int>[];
      final nb = await importFileAsNotebook(store, pdfBytes, 'Apuntes.pdf', taken: {}, onPage: seen.add);
      expect(nb.name, 'Apuntes');
      expect(seen, [1, 2, 3]);
      final doc = await store.loadNotebook(nb);
      expect(doc.sheetCount, 3);
      expect(doc.sheets.every((m) => m.title.isEmpty), isTrue);
      for (var k = 0; k < 3; k++) {
        final its = doc.items.values.where((i) => doc.sheetOfY(i.y) == k).toList();
        expect(its.length, 1);
        expect([its.single.type, its.single.page], ['pdf', k]);
      }
      expect((await listDir('media')).where((n) => n.endsWith('.pdf')).length, 1);
    });

    test('un .vynote exportado se reimporta con su nombre', () async {
      final src = Notebook.create('Origen');
      final d = NotebookDoc(src);
      d.texts['t0'] = TextBlock('t0', 90, 44, 800, 'hola');
      await store.saveNotebook(d);
      final bytes = await exportNotebookBytes(store, src);
      final nb = await importFileAsNotebook(store, bytes, 'cualquiera.vynote', taken: {'Origen'});
      expect(nb.name, 'Origen (importado)');
      expect(nb.id, isNot(src.id));
      expect((await store.loadNotebook(nb)).texts.length, 1);
    });

    test('no soportado o roto: avisa y no deja nada en disco', () async {
      final notebooksBefore = await listDir('notebooks');
      for (final (bytes, name) in [
        (_b('hola texto'), 'nota.txt'),
        (_b('soy texto'), 'falso.png'),
        (Uint8List.fromList([0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 1, 2, 3]), 'roto.png'),
        (Uint8List.fromList([0xFF, 0xD8, 0xFF, 1, 2, 3]), 'roto.jpg'),
      ]) {
        await expectLater(
          importFileAsNotebook(store, bytes, name, taken: {}),
          throwsA(isA<UnsupportedImportException>()),
          reason: name,
        );
      }
      expect(await listDir('media'), isEmpty);
      expect(await listDir('notebooks'), notebooksBefore);
    });
  });
}
