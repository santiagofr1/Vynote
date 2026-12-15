// Casos de integración: library. Los registra app_test.dart (un solo arranque de la app para todos).

import 'package:apuntes/data/storage.dart';
import 'package:apuntes/features/editor/page_editor/page_editor.dart';
import 'package:apuntes/io/export_folder.dart';
import 'package:apuntes/io/media_import.dart';
import 'package:archive/archive.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:intl/intl.dart';
import 'package:material_ui/material_ui.dart';
import 'package:pdf/widgets.dart' as pw;

import '../helpers.dart';
import '../tablet_sim.dart';

/// Registra los casos de library.
void libraryTests() {
  testWidgets('biblioteca: crear cuaderno, nombre arriba, volver guarda lo escrito', (t) async {
    await start(t);
    expect(find.text('Cuadernos'), findsOneWidget);
    await createNotebook(t, 'Física');

    // adentro: el nombre siempre arriba a la izquierda
    expect(find.byKey(const Key('nbTitle')), findsOneWidget);
    expect((t.widget(find.byKey(const Key('nbTitle'))) as Text).data, 'Física');

    final c = sheetCenter(t);
    await stylusLine(t, c, c + const Offset(200, 40));
    expect(editor(t).doc.strokes.length, 1);

    // volver: guarda y muestra la biblioteca
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
    expect(find.byKey(const Key('nb-Física')), findsOneWidget);
    final nb = await savedNotebook('Física');
    final s = Storage(root: root);
    await s.init();
    expect((await s.loadNotebook(nb)).strokes.length, 1, reason: 'el trazo quedó guardado en disco');
  });

  testWidgets(
    'biblioteca: crear cuaderno sin nombre entra igual con "Mi cuaderno <fecha y hora>" (y no repite nombre)',
    (t) async {
      await start(t);
      final hoy = DateFormat('dd/MM/yyyy').format(DateTime.now());
      final nombres = <String>[];
      for (final field in ['', '   ']) {
        await createNotebook(t, field);
        expect(find.byType(PageEditor), findsOneWidget, reason: 'entró al cuaderno');
        final name = (t.widget(find.byKey(const Key('nbTitle'))) as Text).data!;
        expect(name, startsWith('Mi cuaderno '));
        // la fecha de hoy (si la prueba cruza la medianoche entre los dos, no se comprueba)
        if (name.contains(hoy)) expect(name, matches(RegExp(r'^Mi cuaderno \d\d/\d\d/\d{4} \d\d:\d\d( 2)?$')));
        nombres.add(name);
        await t.tap(find.byKey(const Key('back')));
        await settle(t, 1200);
        expect(find.byKey(Key('nb-$name')), findsOneWidget);
      }
      expect(nombres[1], isNot(nombres[0]), reason: 'dos creados en el mismo minuto no se llaman igual');
    },
  );

  testWidgets(
    'importar archivo: un PDF y una imagen crean cada uno un cuaderno nuevo; otro archivo avisa y no crea nada',
    (t) async {
      final pdfBytes = (await t.runAsync(() async {
        final d = pw.Document();
        for (var i = 1; i <= 3; i++) {
          d.addPage(pw.Page(build: (_) => pw.Text('Pagina $i')));
        }
        return Uint8List.fromList(await d.save());
      }))!;
      final imgBytes = (await t.runAsync(() async => (await fakeImage(300, 200)).readAsBytes()))!;
      final saved = Pickers.importFile;
      addTearDown(() => Pickers.importFile = saved);
      await start(t);

      Future<void> importar((Uint8List, String) f) async {
        Pickers.importFile = () async => f;
        await t.tap(find.byKey(const Key('new')));
        await settle(t, 600);
        await t.tap(find.byKey(const Key('importNotebook')));
        await settle(t, 2000);
      }

      await importar((pdfBytes, 'Guia.pdf'));
      expect(find.byKey(const Key('nb-Guia')), findsOneWidget);
      var s = Storage(root: root);
      await s.init();
      var doc = await s.loadNotebook(await savedNotebook('Guia'));
      expect(doc.sheetCount, 3);
      expect(doc.items.values.map((i) => [i.type, i.page]).toList(), [
        ['pdf', 0],
        ['pdf', 1],
        ['pdf', 2],
      ]);

      await importar((imgBytes, 'Foto.png'));
      expect(find.byKey(const Key('nb-Foto')), findsOneWidget);
      doc = await s.loadNotebook(await savedNotebook('Foto'));
      expect(doc.sheetCount, 1);
      expect(doc.items.values.single.type, 'image');

      final before = (await s.loadIndex()).notebooks.length;
      await importar((Uint8List.fromList('hola'.codeUnits), 'nota.txt'));
      expect(find.textContaining('No se puede importar'), findsOneWidget);
      s = Storage(root: root);
      await s.init();
      expect((await s.loadIndex()).notebooks.length, before, reason: 'no se creó nada');
    },
  );

  testWidgets('exportar carpeta: un .zip con una carpeta por cuaderno y sus PNG', (t) async {
    await start(t);
    await createNotebook(t, 'Apuntes'); // se abre solo: dibujar un trazo y volver
    await stylusLine(t, sheetCenter(t) + const Offset(-100, 0), sheetCenter(t) + const Offset(100, 40));
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
    await createFolder(t, 'Facultad');
    await holdOn(t, find.byKey(const Key('nb-Apuntes')));
    await settle(t);
    await t.tap(find.byKey(const Key('moveTo')));
    await settle(t);
    await t.tap(find.byKey(const Key('moveTarget-Facultad')));
    await settle(t, 800);

    Uint8List? zipBytes;
    String? zipName;
    final savedZip = saveFolderZip;
    saveFolderZip = (zip, name, {required texts}) async {
      zipBytes = await zip.readAsBytes();
      zipName = name;
      return true;
    };
    addTearDown(() => saveFolderZip = savedZip);
    await holdOn(t, find.byKey(const Key('folder-Facultad')));
    await settle(t);
    await t.tap(find.byKey(const Key('exportFolder')));
    await settle(t, 600);
    await t.tap(find.byKey(const Key('folderExport-png')));
    for (var i = 0; i < 200 && zipBytes == null; i++) {
      await settle(t, 100);
    }
    expect(zipBytes, isNotNull);
    expect(zipName, 'Facultad');
    final entries = ZipDecoder().decodeBytes(zipBytes!).where((f) => f.isFile).toList();
    expect(entries.map((f) => f.name), ['Facultad/Apuntes/Apuntes - hoja 01.png']);
    expect(entries.single.content.take(4).toList(), [0x89, 0x50, 0x4E, 0x47]);
    // el aviso sale cuando saveFolderZip devuelve y se borra el temporal (E/S real): se espera a que aparezca
    for (var i = 0; i < 40 && find.text('Carpeta exportada').evaluate().isEmpty; i++) {
      await settle(t, 100);
    }
    expect(find.text('Carpeta exportada'), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('importar carpeta: el .zip exportado vuelve con sus subcarpetas y cuadernos', (t) async {
    await start(t);
    await createFolder(t, 'Facultad');
    await t.tap(find.byKey(const Key('folder-Facultad')));
    await settle(t, 800);
    await createNotebook(t, 'Apuntes');
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
    await createFolder(t, 'Sub');
    await t.tap(find.byKey(const Key('folder-Sub')));
    await settle(t, 800);
    await createNotebook(t, 'Parcial');
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
    await t.tap(find.byKey(const Key('up')));
    await settle(t, 800);
    await t.tap(find.byKey(const Key('up')));
    await settle(t, 800);

    Uint8List? zipBytes;
    final savedZip = saveFolderZip, savedPick = Pickers.folderZip;
    saveFolderZip = (zip, name, {required texts}) async {
      zipBytes = await zip.readAsBytes();
      return true;
    };
    addTearDown(() {
      saveFolderZip = savedZip;
      Pickers.folderZip = savedPick;
    });
    await holdOn(t, find.byKey(const Key('folder-Facultad')));
    await settle(t);
    await t.tap(find.byKey(const Key('exportFolder')));
    await settle(t, 600);
    await t.tap(find.byKey(const Key('folderExport-vynote')));
    for (var i = 0; i < 200 && zipBytes == null; i++) {
      await settle(t, 100);
    }
    expect(zipBytes, isNotNull);
    await settle(t, 600);

    Pickers.folderZip = () async => zipBytes;
    await t.tap(find.byKey(const Key('new')));
    await settle(t);
    await t.tap(find.byKey(const Key('importFolder')));
    for (var i = 0; i < 100 && find.textContaining('importada').evaluate().isEmpty; i++) {
      await settle(t, 100);
    }
    expect(find.textContaining('importada'), findsOneWidget);
    expect(find.byKey(const Key('folder-Facultad (2)')), findsOneWidget);
    await t.tap(find.byKey(const Key('folder-Facultad (2)')));
    await settle(t, 800);
    // la carpeta es nueva: los cuadernos conservan su nombre (los repetidos solo cuentan dentro de la misma carpeta)
    expect(find.byKey(const Key('nb-Apuntes')), findsOneWidget);
    expect(find.byKey(const Key('folder-Sub')), findsOneWidget);
    await t.tap(find.byKey(const Key('folder-Sub')));
    await settle(t, 800);
    expect(find.byKey(const Key('nb-Parcial')), findsOneWidget);
    expect(t.takeException(), isNull);
  });

  testWidgets('carpetas: crear, meter un cuaderno, renombrar y sacar', (t) async {
    await start(t);
    await createNotebook(t, 'Suelto'); // se abre solo: volver a la biblioteca
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
    await createFolder(t, 'Facultad');
    expect(find.byKey(const Key('folder-Facultad')), findsOneWidget);

    // meter el cuaderno
    await holdOn(t, find.byKey(const Key('nb-Suelto')));
    await settle(t);
    await t.tap(find.byKey(const Key('moveTo')));
    await settle(t);
    await t.tap(find.byKey(const Key('moveTarget-Facultad')));
    await settle(t, 800);
    expect(find.byKey(const Key('nb-Suelto')), findsNothing);
    await t.tap(find.byKey(const Key('folder-Facultad')));
    await settle(t, 800);
    expect(find.byKey(const Key('nb-Suelto')), findsOneWidget);

    // volver y renombrar la carpeta
    await t.tap(find.byKey(const Key('up')));
    await settle(t, 800);
    await holdOn(t, find.byKey(const Key('folder-Facultad')));
    await settle(t);
    await t.tap(find.text('Renombrar'));
    await settle(t);
    await t.enterText(find.byKey(const Key('askText')), 'Uni');
    await t.tap(find.byKey(const Key('askOk')));
    await settle(t, 800);
    expect(find.byKey(const Key('folder-Uni')), findsOneWidget);

    // borrarla sacando los cuadernos
    await holdOn(t, find.byKey(const Key('folder-Uni')));
    await settle(t);
    await t.tap(find.text('Borrar'));
    await settle(t);
    await t.tap(find.byKey(const Key('folderKeep')));
    await settle(t, 800);
    expect(find.byKey(const Key('folder-Uni')), findsNothing);
    expect(find.byKey(const Key('nb-Suelto')), findsOneWidget);
  });

  testWidgets('carpetas: mover arrastrando (cuaderno a carpeta, deshacer, carpeta a las migas)', (t) async {
    await start(t);
    await createNotebook(t, 'Suelto');
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
    await createFolder(t, 'Facultad');

    /// Mantener apretado de verdad (la tablet no adelanta el reloj con t.longPress) y llevarlo hasta [to].
    Future<void> arrastrar(Finder from, Finder to) async {
      final g = await t.startGesture(t.getCenter(from));
      final end = DateTime.now().add(const Duration(milliseconds: 750));
      while (DateTime.now().isBefore(end)) {
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await t.pump();
      }
      expect(find.byKey(const Key('moveTo')), findsOneWidget, reason: 'el menú aparece mientras sigue apretado');
      final a = t.getCenter(from), b = t.getCenter(to);
      for (var i = 1; i <= 12; i++) {
        await g.moveTo(Offset.lerp(a, b, i / 12)!);
        await t.pump(const Duration(milliseconds: 30));
      }
      expect(find.byKey(const Key('moveTo')), findsNothing, reason: 'al moverse el menú se cierra y arrastra');
      await g.up();
      await settle(t, 800);
    }

    // cuaderno -> carpeta
    await arrastrar(find.byKey(const Key('nb-Suelto')), find.byKey(const Key('folder-Facultad')));
    expect(find.byKey(const Key('nb-Suelto')), findsNothing);
    expect(find.text('Movido a Inicio / Facultad'), findsOneWidget);

    // deshacer desde el aviso
    await t.tap(find.text('Deshacer'));
    await settle(t, 800);
    expect(find.byKey(const Key('nb-Suelto')), findsOneWidget);

    // mantener apretado sin mover: el menú aparece al mantener y queda abierto al soltar
    await holdOn(t, find.byKey(const Key('nb-Suelto')));
    await settle(t);
    expect(find.byKey(const Key('moveTo')), findsOneWidget);
    await t.tapAt(const Offset(5, 5)); // tocar afuera lo cierra
    await settle(t);

    // carpeta Hija adentro de Facultad, y de ahí a "Inicio" en las migas
    await t.tap(find.byKey(const Key('folder-Facultad')));
    await settle(t, 800);
    await createFolder(t, 'Hija');
    await arrastrar(find.byKey(const Key('folder-Hija')), find.byKey(const Key('crumb-inicio')));
    expect(find.byKey(const Key('folder-Hija')), findsNothing);
    await t.tap(find.byKey(const Key('up')));
    await settle(t, 800);
    expect(find.byKey(const Key('folder-Hija')), findsOneWidget, reason: 'ahora está en el inicio');
  });

  testWidgets('buscar en el inicio', (t) async {
    await start(t);
    await createFolder(t, 'Análisis');
    await t.tap(find.byKey(const Key('folder-Análisis')));
    await settle(t, 800);
    await createNotebook(t, 'Álgebra lineal');
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1200);
    await t.tap(find.byKey(const Key('up')));
    await settle(t, 800);
    expect(find.byKey(const Key('nb-Álgebra lineal')), findsNothing);

    await t.enterText(find.byKey(const Key('librarySearch')), 'ALGEBRA');
    await settle(t, 600);
    expect(find.byKey(const Key('nb-Álgebra lineal')), findsOneWidget);
    expect(find.text('Inicio / Análisis'), findsOneWidget);
    await t.enterText(find.byKey(const Key('librarySearch')), 'analisis');
    await settle(t, 600);
    expect(find.byKey(const Key('folder-Análisis')), findsOneWidget);

    await t.tap(find.byKey(const Key('librarySearchClear')));
    await settle(t, 600);
    expect(find.byKey(const Key('nb-Álgebra lineal')), findsNothing);
    expect(find.byKey(const Key('folder-Análisis')), findsOneWidget);
  });

  testWidgets('papelera: borrar manda a la papelera, restaurar lo devuelve y borrar del todo lo saca (issue #84)', (t) async {
    await start(t);
    await createNotebook(t, 'Reciclable');
    final id = (await savedNotebook('Reciclable')).id;
    // borrar desde ⋮: va a la papelera
    await tapMoreIcon(t, 'delete');
    await t.tap(find.byKey(const Key('confirmDelete')));
    await settle(t, 1200);
    expect(find.byKey(const Key('nb-Reciclable')), findsNothing);
    // verla en la papelera y restaurarla
    await t.tap(find.byKey(const Key('libraryMenu')));
    await settle(t, 600);
    await t.tap(find.byKey(const Key('trashMenu')));
    await settle(t, 600);
    expect(find.byKey(Key('trashItem-$id')), findsOneWidget);
    await t.tap(find.byKey(Key('trashRestore-$id')));
    await settle(t, 800);
    expect(find.byKey(Key('trashItem-$id')), findsNothing);
    expect(find.byKey(const Key('trashEmptyText')), findsOneWidget);
    await t.tap(find.byType(BackButton)); // pageBack() busca el BackButton de Flutter, no el de material_ui
    await settle(t, 1200);
    expect(find.byKey(const Key('nb-Reciclable')), findsOneWidget);
    // de nuevo a la papelera y borrarla del todo
    await t.tap(find.byKey(const Key('nb-Reciclable')));
    await settle(t, 1200);
    await tapMoreIcon(t, 'delete');
    await t.tap(find.byKey(const Key('confirmDelete')));
    await settle(t, 1200);
    expect(find.byKey(const Key('nb-Reciclable')), findsNothing);
    await t.tap(find.byKey(const Key('libraryMenu')));
    await settle(t, 600);
    await t.tap(find.byKey(const Key('trashMenu')));
    await settle(t, 600);
    expect(find.byKey(Key('trashItem-$id')), findsOneWidget);
    await t.tap(find.byKey(Key('trashDelete-$id')));
    await settle(t, 400);
    await t.tap(find.byKey(const Key('confirmDelete')));
    await settle(t, 800);
    expect(find.byKey(const Key('trashEmptyText')), findsOneWidget);
  });
}
