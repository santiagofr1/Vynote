// Que la app se vea bien en varios tamaños de pantalla (teléfono, tablet, ventana de PC): por cada tamaño se recorren
// la biblioteca, el cuaderno, sus paneles y diálogos, y en cada paso se comprueba que no haya desbordes (Flutter los
// reporta como excepción) y que los botones de la barra de herramientas queden dentro de la pantalla.
// Corre en Linux (simulando cada pantalla) y en Android.
//
//   flutter test integration_test/layout_sizes_test.dart -d linux
//   flutter test integration_test/layout_sizes_test.dart -d linux --dart-define=LAYOUT_SHOTS=/tmp/vynote_layout
//     -> además guarda un PNG por paso y tamaño en ese directorio, para revisarlos a ojo (solo en Linux)

import 'dart:io';

import 'package:apuntes/app/app.dart';
import 'package:apuntes/data/storage.dart';
import 'package:apuntes/features/editor/page_editor/page_editor.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import '../test/helpers/fake_backend.dart';
import '../test/helpers/fake_remote_store.dart';
import 'screenshots_data.dart';
import 'tablet_sim.dart';

const _shotsDir = String.fromEnvironment('LAYOUT_SHOTS');

/// (nombre corto para el archivo, nombre del test, pantalla física, densidad, barra de estado en px)
typedef _Size = (String, String, Size, double, double);

final _sizes = <_Size>[
  ('telefono_vertical', 'teléfono vertical', const Size(1080, 2340), 2.625, 24 * 2.625),
  ('telefono_horizontal', 'teléfono horizontal', const Size(2340, 1080), 2.625, 0),
  ('tablet_vertical', 'tablet vertical', kTabletPhysical, kTabletDpr, kTabletTop),
  ('tablet_horizontal', 'tablet horizontal', const Size(2000, 1128), 1.5, 0),
  ('tablet_grande_vertical', 'tablet grande vertical', const Size(1600, 2560), 2.0, 0),
  ('pc', 'ventana de PC', const Size(1280, 800), 1.0, 0),
  ('pc_chica', 'ventana de PC chica', const Size(800, 600), 1.0, 0),
];

/// Botones de la barra de arriba y de herramientas del cuaderno (los que existan en ese momento).
final _toolbarKeys = <Key>[
  const Key('back'),
  const Key('reading'),
  const Key('insert'),
  const Key('indexBtn'),
  const Key('pagesBtn'),
  const Key('bookmarkSheet'),
  const Key('more'),
  for (final n in ['pen', 'hl', 'paint', 'shape', 'text', 'select', 'title']) ValueKey('tool-$n'),
];

void main() {
  IntegrationTestWidgetsFlutterBinding.ensureInitialized();

  setUpAll(() async {
    if (!Platform.isAndroid) await loadRoboto();
    if (_shotsDir.isNotEmpty) Directory(_shotsDir).createSync(recursive: true);
  });

  for (final (slug, name, physical, dpr, top) in _sizes) {
    testWidgets('pantalla $name: biblioteca, cuaderno, paneles, diálogos y sincronización sin desbordes', (t) async {
      forceSpanish(t);
      simulateTablet(t, physical: physical, dpr: dpr, top: top);
      final screen = Offset.zero & (physical / dpr);
      final root = await Directory.systemTemp.createTemp('apuntes_layout');
      addTearDown(() async {
        await Storage.settleWrites();
        if (await root.exists()) await root.delete(recursive: true);
      });
      final s = Storage(root: root);
      await s.init();
      await seedLibrary(s);

      Future<void> settle([int ms = 400]) async {
        for (var i = 0; i < ms ~/ 50; i++) {
          await t.pump(const Duration(milliseconds: 50));
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
      }

      var n = 0;
      // fin de cada paso: sin excepciones (desbordes), botones dentro de la pantalla y, si se pidió, la captura
      Future<void> check(String step) async {
        await settle(300);
        if (_shotsDir.isNotEmpty && !Platform.isAndroid) {
          await saveShot(t, '$_shotsDir/${slug}_${(++n).toString().padLeft(2, '0')}_$step.png');
        }
        expect(t.takeException(), isNull, reason: '[$name] $step: excepción (¿desborde?)');
        for (final k in _toolbarKeys) {
          final f = find.byKey(k);
          if (f.evaluate().isEmpty) continue;
          final r = t.getRect(f.first);
          expect(
            screen.inflate(.5).contains(r.topLeft) && screen.inflate(.5).contains(r.bottomRight),
            isTrue,
            reason: '[$name] $step: el botón $k queda fuera de la pantalla ($r, pantalla $screen)',
          );
        }
      }

      // cierra lo que esté abierto arriba (hoja o diálogo) como el botón atrás del sistema
      Future<void> pop() async {
        await t.binding.handlePopRoute();
        await settle(500);
      }

      await t.pumpWidget(ApuntesApp(root: root));
      await settle(3000);
      await check('biblioteca');

      final nb = find.byKey(Key('nb-$nbPhysics'));
      await t.ensureVisible(nb);
      await settle(300);
      await t.tap(nb);
      await settle(3500);
      await check('cuaderno');

      await t.tap(find.byKey(const Key('pagesBtn')));
      await settle(1200);
      // teléfono vertical: el panel va encima de la hoja y puede tapar la barra de herramientas del editor; el chequeo
      // es geométrico (el botón está dentro de la pantalla), así que vale igual; los de la barra de arriba siguen a la vista
      await check('panel_de_hojas');
      await t.tap(find.byKey(const Key('pagesBtn')));
      await settle(600);
      await check('panel_de_hojas_cerrado');

      await t.tap(find.byKey(const Key('indexBtn')));
      await settle(1200);
      await check('indice');
      await t.tap(find.byKey(const Key('indexBtn')));
      await settle(600);
      await check('indice_cerrado');

      // el lápiz ya viene elegido: tocarlo de nuevo abre sus opciones
      await t.tap(find.byKey(const ValueKey('tool-pen')));
      await settle(800);
      await check('panel_del_lapiz');
      await pop();
      await check('panel_del_lapiz_cerrado');

      // menú ⋮ > Exportar, y ⋮ > Estilo de hoja
      await t.tap(find.byKey(const Key('more')));
      await settle(500);
      await check('menu_mas');
      await t.tap(find.text('Exportar'));
      await settle(800);
      await check('exportar');
      await pop();

      await t.tap(find.byKey(const Key('more')));
      await settle(500);
      await t.tap(find.text('Estilo de hoja'));
      await settle(800);
      await check('estilo_de_hoja');
      await pop();

      await t.tap(find.byKey(const Key('back')));
      await settle(1500);
      await check('volver');

      // la hoja de sincronización con Google Drive (remoto y cuenta de mentira; nunca el Google real)
      await t.pumpWidget(
        ApuntesApp(
          key: UniqueKey(),
          root: root,
          backend: FakeBackend(FakeRemoteStore(), account: 'ana@example.com'),
        ),
      );
      await settle(2500);
      await t.tap(find.byKey(const Key('libraryMenu')));
      await settle();
      await t.tap(find.byKey(const Key('syncMenu')));
      await settle(600);
      await t.tap(find.byKey(const Key('syncConnect')));
      for (var i = 0; i < 60 && find.byKey(const Key('syncNow')).evaluate().isEmpty; i++) {
        await settle(100);
      }
      await check('sincronizacion');

      await t.pumpWidget(const SizedBox());
      await settle(800);
    });
  }

  // teléfono vertical (411 dp): el panel de hojas va encima de la hoja (no le come el ancho) y se cierra tocando el fondo
  testWidgets(
    'pantalla teléfono vertical: con el panel de hojas abierto la barra de herramientas entra en la pantalla',
    (t) async {
      forceSpanish(t);
      simulateTablet(t, physical: const Size(1080, 2340), dpr: 2.625, top: 24 * 2.625);
      final root = await Directory.systemTemp.createTemp('apuntes_layout');
      addTearDown(() async {
        await Storage.settleWrites();
        if (await root.exists()) await root.delete(recursive: true);
      });
      final s = Storage(root: root);
      await s.init();
      await seedLibrary(s);
      await t.pumpWidget(ApuntesApp(root: root));
      await t.pump(const Duration(seconds: 3));
      await t.tap(find.byKey(Key('nb-$nbPhysics')));
      await t.pump(const Duration(seconds: 3));
      final screen = Offset.zero & (const Size(1080, 2340) / 2.625);
      await t.tap(find.byKey(const Key('pagesBtn')));
      await t.pump(const Duration(seconds: 1));
      expect(find.byKey(const Key('panelScrim')), findsOneWidget);
      final ed = t.getRect(find.byType(PageEditor));
      expect(
        (ed.width - screen.width).abs(),
        lessThanOrEqualTo(1),
        reason: 'la hoja tiene que ocupar todo el ancho ($ed)',
      );
      // el panel tapa el centro del fondo: se toca el tramo que sobra a la derecha
      await t.tapAt(Offset(screen.width - 20, screen.height / 2));
      await t.pump(const Duration(seconds: 1));
      expect(find.byKey(const Key('panelScrim')), findsNothing);
      for (final n in ['pen', 'hl']) {
        final r = t.getRect(find.byKey(ValueKey('tool-$n')));
        expect(
          screen.contains(r.topLeft) && screen.contains(r.bottomRight),
          isTrue,
          reason: 'tool-$n fuera de la pantalla ($r)',
        );
      }
      expect(t.takeException(), isNull);
    },
  );
}
