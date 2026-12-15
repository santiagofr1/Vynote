import 'dart:io';

import 'package:apuntes/app/app.dart';
import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/data/storage.dart';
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
    expect(find.byType(NotebookCard), findsNothing);
    await t.tap(k('deskLibViewGrid'));
    await settle(t, 600);
    expect(find.byType(NotebookCard), findsWidgets);
    expect(k('deskLibPreview'), findsNothing);
    expect(libState(t).tools.libraryView, 'grid');
    final prefs = await t.runAsync(() async {
      final s = Storage(root: root, options: _opts);
      await s.init();
      return s.loadPrefsSettled();
    });
    expect(prefs?['libraryView'], 'grid');
  });

  caso('con android se ve la biblioteca de siempre', (t) async {
    await open(t, platform: TargetPlatform.android);
    expect(k('new'), findsOneWidget);
    expect(k('deskLibViewList'), findsNothing);
    expect(find.byType(NotebookCard), findsWidgets);
  });
}
