import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/features/editor/panels/toolbar_customize_dialog.dart';
import 'package:apuntes/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void main() {
  // Abre el diálogo con un botón; [result] guarda lo que devolvió.
  Future<List<bool>> open(WidgetTester t, ToolState ts) async {
    final result = <bool>[];
    await t.binding.setSurfaceSize(const Size(800, 1000));
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: L.supportedLocales,
        locale: const Locale('es'),
        home: Builder(
          builder: (context) => Scaffold(
            body: TextButton(
              key: const Key('open'),
              onPressed: () async => result.add(await showToolbarCustomizeDialog(context, ts)),
              child: const Text('abrir'),
            ),
          ),
        ),
      ),
    );
    await t.tap(find.byKey(const Key('open')));
    await t.pumpAndSettle();
    return result;
  }

  testWidgets('apagar una herramienta y tocar Listo la esconde y devuelve true', (t) async {
    final ts = ToolState();
    final r = await open(t, ts);
    expect(find.byKey(const Key('toolbarCustomize')), findsOneWidget);
    await t.tap(find.byKey(const ValueKey('barShow-laser')));
    await t.pumpAndSettle();
    expect(ts.barHidden, isEmpty, reason: 'recién al tocar Listo se aplica');
    await t.tap(find.byKey(const Key('toolbarCustomizeDone')));
    await t.pumpAndSettle();
    expect(r, [true]);
    expect(ts.barHidden, {'laser'});
  });

  testWidgets('Listo sin cambios devuelve false', (t) async {
    final ts = ToolState();
    final r = await open(t, ts);
    await t.tap(find.byKey(const Key('toolbarCustomizeDone')));
    await t.pumpAndSettle();
    expect(r, [false]);
  });

  testWidgets('arrastrar la agarradera de una fila cambia el orden', (t) async {
    final ts = ToolState();
    final r = await open(t, ts);
    final handle = find.descendant(
      of: find.byKey(const ValueKey('barRow-title')),
      matching: find.byType(ReorderableDragStartListener),
    );
    // sube la última fila hasta arriba de la primera
    final dy = t.getRect(find.byKey(const ValueKey('barRow-pen'))).top - t.getCenter(handle).dy - 4;
    final g = await t.startGesture(t.getCenter(handle));
    for (var i = 1; i <= 10; i++) {
      await g.moveBy(Offset(0, dy / 10));
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('toolbarCustomizeDone')));
    await t.pumpAndSettle();
    expect(r, [true]);
    expect(ts.barOrder.first, 'title');
    expect(ts.barOrder.length, ToolState.kBarItems.length);
  });

  testWidgets('la última herramienta visible no se puede apagar', (t) async {
    final ts = ToolState();
    await open(t, ts);
    for (final x in ToolState.kBarTools.skip(1)) {
      await t.ensureVisible(find.byKey(ValueKey('barShow-${x.name}')));
      await t.tap(find.byKey(ValueKey('barShow-${x.name}')));
      await t.pumpAndSettle();
    }
    final sw = t.widget<Switch>(find.byKey(const ValueKey('barShow-pen')));
    expect(sw.onChanged, isNull);
    // las otras (apagadas) se pueden volver a prender
    expect(t.widget<Switch>(find.byKey(const ValueKey('barShow-hl'))).onChanged, isNotNull);
  });

  testWidgets('Restablecer + Listo vuelve a fábrica', (t) async {
    final ts = ToolState()
      ..barOrder = ToolState.kBarItems.reversed.toList()
      ..barHidden = {'laser', 'title', 'colors'};
    final r = await open(t, ts);
    await t.tap(find.byKey(const Key('toolbarCustomizeReset')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('toolbarCustomizeDone')));
    await t.pumpAndSettle();
    expect(r, [true]);
    expect(ts.barOrder, ToolState.kBarItems);
    expect(ts.barHidden, isEmpty);
  });

  testWidgets('los bloques de colores y de deshacer se mueven y se esconden', (t) async {
    final ts = ToolState();
    final r = await open(t, ts);
    expect(find.byKey(const ValueKey('barRow-colors')), findsOneWidget);
    expect(find.byKey(const ValueKey('barRow-history')), findsOneWidget);
    expect(find.text('Colores'), findsOneWidget);
    expect(find.text('Deshacer y rehacer'), findsOneWidget);
    expect(find.text('Con el candado del zoom'), findsOneWidget);
    // sube Colores hasta arriba de la primera fila
    final handle = find.descendant(
      of: find.byKey(const ValueKey('barRow-colors')),
      matching: find.byType(ReorderableDragStartListener),
    );
    final dy = t.getRect(find.byKey(const ValueKey('barRow-pen'))).top - t.getCenter(handle).dy - 4;
    final g = await t.startGesture(t.getCenter(handle));
    for (var i = 1; i <= 10; i++) {
      await g.moveBy(Offset(0, dy / 10));
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await t.pumpAndSettle();
    await t.ensureVisible(find.byKey(const ValueKey('barShow-history')));
    await t.tap(find.byKey(const ValueKey('barShow-history')));
    await t.pumpAndSettle();
    await t.tap(find.byKey(const Key('toolbarCustomizeDone')));
    await t.pumpAndSettle();
    expect(r, [true]);
    expect(ts.barOrder.first, 'colors');
    expect(ts.barHidden, {'history'});
  });

  testWidgets('los interruptores de los bloques siguen activos con una sola herramienta visible', (t) async {
    final ts = ToolState();
    await open(t, ts);
    for (final x in ToolState.kBarTools.skip(1)) {
      await t.ensureVisible(find.byKey(ValueKey('barShow-${x.name}')));
      await t.tap(find.byKey(ValueKey('barShow-${x.name}')));
      await t.pumpAndSettle();
    }
    expect(t.widget<Switch>(find.byKey(const ValueKey('barShow-pen'))).onChanged, isNull);
    await t.ensureVisible(find.byKey(const ValueKey('barShow-colors')));
    expect(t.widget<Switch>(find.byKey(const ValueKey('barShow-colors'))).onChanged, isNotNull);
    await t.ensureVisible(find.byKey(const ValueKey('barShow-history')));
    expect(t.widget<Switch>(find.byKey(const ValueKey('barShow-history'))).onChanged, isNotNull);
  });
}
