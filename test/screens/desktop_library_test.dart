import 'dart:io';

import 'package:apuntes/app/app.dart';
import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/data/storage.dart';
import 'package:apuntes/features/library/desktop/molecules/book_tile.dart';
import 'package:apuntes/features/library/desktop/organisms/covers.dart';
import 'package:apuntes/features/library/library_screen.dart';
import 'package:apuntes/features/library/notebook_card.dart';
import 'package:apuntes/features/notebook/notebook_screen.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

/// Sin isolates: Isolate.run no anda dentro del reloj falso de los tests de widgets.
const _opts = StorageOptions(isolates: false);

/// La biblioteca con la interfaz de escritorio (plataforma linux): lista, árbol, vista previa y portadas.
/// Con la plataforma de siempre (android) tiene que verse la biblioteca táctil.
void main() {
  late Directory root;

  setUp(() async {
    root = await Directory.systemTemp.createTemp('apuntes_desktop_library');
  });
  tearDown(() async {
    debugDefaultTargetPlatformOverride = null;
    await Storage.settleWrites();
    if (await root.exists()) await root.delete(recursive: true);
  });

  Future<void> settle(WidgetTester t, [int ms = 600]) async {
    for (var i = 0; i < ms ~/ 100; i++) {
      await t.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await t.pump(const Duration(milliseconds: 100));
    }
  }

  Future<void> until(WidgetTester t, bool Function() ok, {int max = 100}) async {
    for (var i = 0; i < max && !ok(); i++) {
      await settle(t, 100);
    }
  }

  // Inicio ─ Facultad (f1) ─ Análisis (f2)
  //        ├ "Álgebra" (n1, en Facultad)
  //        ├ "Suelto" (n2, favorito)
  //        └ "Apuntes" (n3)
  Future<void> seed() async {
    final s = Storage(root: root, options: _opts);
    await s.init();
    final n1 = Notebook('n1', 'Álgebra', folder: 'f1')..updated = 3000;
    final n2 = Notebook('n2', 'Suelto')
      ..favorite = true
      ..updated = 2000;
    final n3 = Notebook('n3', 'Apuntes')..updated = 1000;
    for (final n in [n1, n2, n3]) {
      await s.saveNotebook(NotebookDoc(n));
    }
    await s.saveIndex(
      NotesIndex(
        notebooks: [n1, n2, n3],
        folders: [Folder('f1', 'Facultad'), Folder('f2', 'Análisis', parent: 'f1')],
      ),
    );
  }

  Future<void> open(WidgetTester t, {TargetPlatform platform = TargetPlatform.linux}) async {
    debugDefaultTargetPlatformOverride = platform;
    t.view.physicalSize = const Size(1440, 900);
    t.view.devicePixelRatio = 1;
    addTearDown(t.view.reset);
    final prev = FlutterError.onError;
    FlutterError.onError = (d) {
      if (!d.exceptionAsString().contains('overflowed')) prev?.call(d);
    };
    addTearDown(() => FlutterError.onError = prev);
    await t.runAsync(seed);
    await t.pumpWidget(VynoteApp(root: root, storageOptions: _opts));
    await until(t, () => find.byKey(const Key('nb-Suelto')).evaluate().isNotEmpty || find.byKey(const Key('deskLibRow-n2')).evaluate().isNotEmpty);
    await settle(t, 400);
  }

  /// Cada test simula una plataforma (open la pone) y la deja como estaba al terminar.
  void caso(String name, Future<void> Function(WidgetTester t) body) {
    testWidgets(name, (t) async {
      try {
        await body(t);
      } finally {
        debugDefaultTargetPlatformOverride = null;
      }
    });
  }

  Finder k(String key) => find.byKey(Key(key));
  dynamic libState(WidgetTester t) => t.state(find.byType(Library));

  caso('se ve la lista con carpetas y cuadernos, y no hay botón flotante', (t) async {
    await open(t);
    expect(k('deskLibViewList'), findsOneWidget);
    expect(k('deskLibRow-f1'), findsOneWidget);
    expect(k('deskLibRow-n2'), findsOneWidget);
    expect(k('deskLibRow-n3'), findsOneWidget);
    expect(k('deskLibRow-n1'), findsNothing); // está adentro de Facultad
    expect(find.byType(FloatingActionButton), findsNothing);
    expect(k('deskLibTree-f1'), findsOneWidget);
  });

  caso('un clic selecciona y muestra la vista previa; doble clic abre', (t) async {
    await open(t);
    expect(k('deskLibOpen'), findsNothing);
    await t.tap(k('deskLibRow-n3'));
    await settle(t, 400);
    expect(k('deskLibOpen'), findsOneWidget);
    expect(find.descendant(of: k('deskLibPreview'), matching: find.text('Apuntes')), findsOneWidget);
    await t.tap(k('deskLibRow-n3'));
    await t.pump(const Duration(milliseconds: 60));
    await t.tap(k('deskLibRow-n3'));
    await until(t, () => find.byType(NotebookScreen).evaluate().isNotEmpty);
    expect(find.byType(NotebookScreen), findsOneWidget);
  });

  caso('el árbol navega a la carpeta y las migas muestran su nombre', (t) async {
    await open(t);
    await t.tap(k('deskLibTree-f1'));
    await settle(t, 400);
    expect(find.descendant(of: k('deskLibTitle'), matching: find.text('Facultad')), findsOneWidget);
    expect(k('deskLibRow-n1'), findsOneWidget);
    expect(k('deskLibRow-n3'), findsNothing);
    expect(k('deskLibRow-f2'), findsOneWidget);
    // la rama de la carpeta abierta queda desplegada en el árbol
    expect(k('deskLibTree-f2'), findsOneWidget);
    // Biblioteca vuelve al inicio
    await t.tap(k('deskLibHome'));
    await settle(t, 400);
    expect(k('deskLibRow-n3'), findsOneWidget);
  });

  caso('Favoritos muestra solo los favoritos', (t) async {
    await open(t);
    await t.tap(k('deskLibFav'));
    await settle(t, 400);
    expect(k('deskLibRow-n2'), findsOneWidget);
    expect(k('deskLibRow-n3'), findsNothing);
    expect(k('deskLibRow-n1'), findsNothing);
    expect(k('deskLibRow-f1'), findsNothing);
    await t.tap(k('deskLibRecent'));
    await settle(t, 400);
    expect(k('deskLibRow-n1'), findsOneWidget); // los recientes salen de todas las carpetas
    expect(k('deskLibRow-n3'), findsOneWidget);
  });

  caso('(#54) se agrega y se saca de favoritos con el clic derecho y desde la vista previa', (t) async {
    await open(t);
    // clic derecho en "Apuntes" → Agregar a favoritos
    await t.tap(k('deskLibRow-n3'), buttons: kSecondaryButton);
    await settle(t, 300);
    expect(find.descendant(of: k('optionsMenu'), matching: find.text('Agregar a favoritos')), findsOneWidget);
    await t.tap(k('favoriteToggle'));
    await settle(t, 400);
    expect(k('deskLibFavMark-n3'), findsOneWidget);
    await t.tap(k('deskLibFav'));
    await settle(t, 400);
    expect(k('deskLibRow-n3'), findsOneWidget);
    // desde la vista previa se saca: desaparece de Favoritos y queda guardado así
    await t.tap(k('deskLibRow-n3'));
    await settle(t, 300);
    expect(find.descendant(of: k('deskLibFavorite'), matching: find.text('Quitar de favoritos')), findsOneWidget);
    await t.tap(k('deskLibFavorite'));
    await settle(t, 400);
    expect(k('deskLibRow-n3'), findsNothing);
    // sacando también el último, Favoritos explica cómo marcar uno
    await t.tap(k('deskLibRow-n2'), buttons: kSecondaryButton);
    await settle(t, 300);
    expect(find.descendant(of: k('optionsMenu'), matching: find.text('Quitar de favoritos')), findsOneWidget);
    await t.tap(k('favoriteToggle'));
    await settle(t, 400);
    expect(k('deskLibRow-n2'), findsNothing);
    expect(find.textContaining('Todavía no hay favoritos'), findsOneWidget);
    // el guardado va por pasos de disco que avanzan con el reloj: se bombea hasta que termine
    final s = Storage(root: root, options: _opts);
    await t.runAsync(s.init);
    var favs = -1;
    for (var i = 0; i < 100 && favs != 0; i++) {
      await settle(t, 100);
      favs = await t.runAsync(() async => (await s.loadIndex()).notebooks.where((n) => n.favorite).length) ?? -1;
    }
    expect(favs, 0);
  });

  caso('las flechas mueven la selección y Enter abre la carpeta', (t) async {
    await open(t);
    await t.sendKeyEvent(LogicalKeyboardKey.arrowDown);
    await settle(t, 200);
    expect(find.descendant(of: k('deskLibPreview'), matching: find.text('Facultad')), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.enter);
    await settle(t, 400);
    expect(find.descendant(of: k('deskLibTitle'), matching: find.text('Facultad')), findsOneWidget);
    await t.sendKeyEvent(LogicalKeyboardKey.backspace); // sube una carpeta
    await settle(t, 400);
    expect(k('deskLibRow-n3'), findsOneWidget);
  });

  caso('cambiar a portadas muestra las tarjetas y se guarda la elección', (t) async {
    await open(t);
    expect(find.byType(BookTile), findsNothing);
    await t.tap(k('deskLibViewGrid'));
    await settle(t, 600);
    expect(find.byType(BookTile), findsWidgets);
    expect(k('deskLibPreview'), findsOneWidget);
    expect(libState(t).tools.libraryView, 'grid');
    final prefs = await t.runAsync(() async {
      final s = Storage(root: root, options: _opts);
      await s.init();
      return s.loadPrefsSettled();
    });
    expect(prefs?['libraryView'], 'grid');
  });

  Future<void> portadas(WidgetTester t) async {
    await open(t);
    await t.tap(k('deskLibViewGrid'));
    await settle(t, 600);
  }

  caso('en portadas un clic selecciona y muestra la vista previa; doble clic abre', (t) async {
    await portadas(t);
    await t.tap(k('nb-Apuntes'));
    await settle(t, 500);
    expect(find.byType(NotebookScreen), findsNothing);
    expect(find.descendant(of: k('deskLibPreview'), matching: find.text('Apuntes')), findsWidgets);
    expect(k('deskLibOpen'), findsOneWidget);
    await t.tap(k('nb-Apuntes'));
    await t.pump(const Duration(milliseconds: 60));
    await t.tap(k('nb-Apuntes'));
    await until(t, () => find.byType(NotebookScreen).evaluate().isNotEmpty);
    expect(find.byType(NotebookScreen), findsOneWidget);
  });

  caso('en portadas las flechas recorren la grilla; Enter, F2 y Supr actúan', (t) async {
    await portadas(t);
    String? sel() => libState(t).deskSel as String?;
    Future<void> press(LogicalKeyboardKey key) async {
      await t.sendKeyEvent(key);
      await settle(t, 300);
    }

    await press(LogicalKeyboardKey.arrowRight);
    expect(sel(), 'f1'); // carpetas primero
    await press(LogicalKeyboardKey.arrowDown);
    expect(sel(), 'n2'); // el favorito va primero entre los cuadernos
    await press(LogicalKeyboardKey.arrowRight);
    expect(sel(), 'n3');
    await press(LogicalKeyboardKey.arrowLeft);
    expect(sel(), 'n2');
    await press(LogicalKeyboardKey.arrowUp);
    expect(sel(), 'f1');
    await press(LogicalKeyboardKey.f2);
    expect(k('askText'), findsOneWidget);
    await press(LogicalKeyboardKey.escape);
    await press(LogicalKeyboardKey.delete);
    expect(k('folderKeep'), findsOneWidget);
    await press(LogicalKeyboardKey.escape);
    await press(LogicalKeyboardKey.enter);
    expect(find.descendant(of: k('deskLibTitle'), matching: find.text('Facultad')), findsOneWidget);
  });

  caso('en portadas las flechas pasan entre las fichas de carpetas y las tapas', (t) async {
    await portadas(t);
    String? sel() => libState(t).deskSel as String?;
    Future<void> press(LogicalKeyboardKey key) async {
      await t.sendKeyEvent(key);
      await settle(t, 300);
    }

    // las fichas son apaisadas y quedan arriba de las tapas
    final tile = t.getRect(k('folder-Facultad'));
    expect(tile.width, greaterThanOrEqualTo(210));
    expect(tile.width, greaterThan(tile.height * 2));
    expect(tile.bottom, lessThan(t.getRect(k('nb-Suelto')).top));
    await press(LogicalKeyboardKey.arrowRight); // f1
    await press(LogicalKeyboardKey.arrowDown);
    expect(sel(), 'n2');
    await press(LogicalKeyboardKey.arrowUp);
    expect(sel(), 'f1');
    // desde una tapa de más a la derecha se sube a la única ficha
    await press(LogicalKeyboardKey.arrowDown);
    await press(LogicalKeyboardKey.arrowRight);
    expect(sel(), 'n3');
    await press(LogicalKeyboardKey.arrowUp);
    expect(sel(), 'f1');
  });

  test('flechas entre bloques: se cambia a la columna que queda debajo o encima', () {
    // 4 fichas en 2 columnas y 6 tapas en 4 columnas
    int move(int i, int dy) => LibraryCovers.move(i, 0, dy, nf: 4, nn: 6, fcols: 2, ncols: 4);
    expect(move(0, 1), 2); // dentro de las fichas
    expect(move(2, 1), 5); // ficha izquierda → segunda tapa (bajo su centro)
    expect(move(3, 1), 7); // ficha derecha → cuarta tapa
    expect(move(4, -1), 2);
    expect(move(5, -1), 2);
    expect(move(6, -1), 3);
    expect(move(7, -1), 3);
    expect(move(8, -1), 4); // segunda fila de tapas: sube a la primera
    // última fila de fichas incompleta: a la última que haya
    expect(LibraryCovers.move(3 + 3, 0, -1, nf: 3, nn: 4, fcols: 2, ncols: 4), 2);
  });

  caso('el panel lateral despliega los cuadernos de una carpeta: un clic selecciona, dos abren', (t) async {
    await open(t);
    expect(k('deskLibTreeNb-n1'), findsNothing);
    await t.tap(k('deskLibToggle-f1'));
    await settle(t, 300);
    expect(k('deskLibTree-f2'), findsOneWidget);
    await t.tap(k('deskLibTreeNb-n1'));
    await settle(t, 500);
    expect(find.descendant(of: k('deskLibPreview'), matching: find.text('Álgebra')), findsOneWidget);
    expect(find.descendant(of: k('deskLibTitle'), matching: find.text('Facultad')), findsOneWidget);
    await t.tap(k('deskLibTreeNb-n1'));
    await t.pump(const Duration(milliseconds: 60));
    await t.tap(k('deskLibTreeNb-n1'));
    await until(t, () => find.byType(NotebookScreen).evaluate().isNotEmpty);
    expect(find.byType(NotebookScreen), findsOneWidget);
  });

  caso('"Nuevo" ofrece cuaderno, carpeta e importar, y "Carpeta nueva" del panel la crea', (t) async {
    await open(t);
    await t.tap(k('deskLibNew'));
    await settle(t, 300);
    for (final key in ['deskLibNewNotebook', 'deskLibNewFolder', 'deskLibImport', 'deskLibImportFolder']) {
      expect(k(key), findsOneWidget);
    }
    await t.tap(k('deskLibNew'));
    await settle(t, 300);
    await t.tap(k('deskLibTreeNewFolder'));
    await settle(t, 400);
    expect(k('askText'), findsOneWidget);
  });

  caso('la Papelera muestra cuántos cuadernos tiene', (t) async {
    await open(t);
    expect(find.descendant(of: k('deskLibTrash'), matching: find.text('Vacía')), findsOneWidget);
    await t.tap(k('deskLibRow-n3'));
    await settle(t, 300);
    await t.tap(k('deskLibDelete'));
    await settle(t, 300);
    await t.tap(find.byType(FilledButton).last);
    await until(t, () => find.descendant(of: k('deskLibTrash'), matching: find.text('1 cuaderno')).evaluate().isNotEmpty);
    expect(find.descendant(of: k('deskLibTrash'), matching: find.text('1 cuaderno')), findsOneWidget);
  });

  caso('con android se ve la biblioteca de siempre', (t) async {
    await open(t, platform: TargetPlatform.android);
    expect(k('new'), findsOneWidget);
    expect(k('deskLibViewList'), findsNothing);
    expect(find.byType(NotebookCard), findsWidgets);
  });
}
