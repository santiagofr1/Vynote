import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/features/editor/panels/toolbar.dart';
import 'package:apuntes/l10n/l10n.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_ui/material_ui.dart';

void _noop() {}

void main() {
  Future<void> pump(
    WidgetTester t,
    double w, {
    double h = 56,
    bool vertical = false,
    bool clip = false,
    ValueChanged<int>? onUse,
    Tool tool = Tool.pen,
    void Function(ToolState)? config,
    VoidCallback? onCustomize = _noop,
  }) async {
    final ts = ToolState()
      ..dock = vertical ? 'left' : 'top'
      ..tool = tool;
    config?.call(ts);
    if (clip) ts.clipboard.strokes.add(Stroke('a', 'pen', '#000000', 1, [0, 0, .5, 1, 1, .5]));
    await t.binding.setSurfaceSize(Size(w, vertical ? h : 400));
    t.view.devicePixelRatio = 1;
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: L.supportedLocales,
        locale: const Locale('es'),

        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: vertical ? 60 : w,
              height: vertical ? h : null,
              child: EditorToolbar(
                ts: ts,
                vertical: vertical,
                grip: SizedBox(width: vertical ? 60 : 26, height: vertical ? 26 : 56),
                canUndo: true,
                canRedo: false,
                onToolTap: (_) {},
                onToolLongPress: (_) {},
                onUseFavorite: onUse ?? (_) {},
                onOpenPanel: () {},
                onUndo: () {},
                onRedo: () {},
                onToggleZoomLock: () {},
                onCustomize: onCustomize,
              ),
            ),
          ),
        ),
      ),
    );
  }

  testWidgets('barra arriba: sin desbordes a 360, 600, 800 y 1280 dp', (t) async {
    for (final w in [360.0, 600.0, 800.0, 1280.0]) {
      await pump(t, w);
      expect(t.takeException(), isNull, reason: 'ancho $w');
    }
  });

  testWidgets('engranaje: llama a onCustomize al tocarlo y no aparece sin el callback', (t) async {
    var n = 0;
    await pump(t, 1400, onCustomize: () => n++);
    expect(find.byKey(const Key('toolCustomize')), findsOneWidget);
    await t.tap(find.byKey(const Key('toolCustomize')));
    expect(n, 1);
    await pump(t, 1400, onCustomize: null);
    expect(find.byKey(const Key('toolCustomize')), findsNothing);
    // sin engranaje el ancho fijo baja 48: entra justo en 628
    await pump(t, 628, onCustomize: null);
    expect(t.takeException(), isNull);
    expect(t.state<ScrollableState>(find.byType(Scrollable)).position.maxScrollExtent, 0);
  });

  testWidgets('tocar un favorito pide elegirlo', (t) async {
    final pedidos = <int>[];
    await pump(t, 1400, onUse: pedidos.add);
    final fav = find.byKey(const ValueKey('fav-1'));
    await t.tap(fav);
    expect(pedidos, [1]);
  });

  testWidgets('barra al costado: muestra todos los favoritos (hasta 8)', (t) async {
    final ts = ToolState()..dock = 'left';
    while (ts.addFavorite()) {}
    await t.binding.setSurfaceSize(const Size(300, 800));
    t.view.devicePixelRatio = 1;
    addTearDown(() => t.binding.setSurfaceSize(null));
    await t.pumpWidget(
      MaterialApp(
        localizationsDelegates: appLocalizationsDelegates,
        supportedLocales: L.supportedLocales,
        home: Scaffold(
          body: Align(
            alignment: Alignment.topLeft,
            child: SizedBox(
              width: 60,
              height: 800,
              child: EditorToolbar(
                ts: ts,
                vertical: true,
                grip: const SizedBox(width: 60, height: 26),
                canUndo: false,
                canRedo: false,
                onToolTap: (_) {},
                onToolLongPress: (_) {},
                onUseFavorite: (_) {},
                onOpenPanel: () {},
                onUndo: () {},
                onRedo: () {},
                onToggleZoomLock: () {},
              ),
            ),
          ),
        ),
      ),
    );
    for (var i = 0; i < 8; i++) {
      expect(find.byKey(ValueKey('fav-$i')), findsOneWidget);
    }
  });

  testWidgets('sin botones de Pegar ni de fondo (issue #29); sin colores no desborda con el ancho fijo', (t) async {
    await pump(t, 1400);
    expect(find.byTooltip('Pegar'), findsNothing);
    expect(find.byTooltip('Fondo de la hoja'), findsNothing);
    // ancho fijo medido (676, con engranaje y padding): justo entra, sin colores y sin desplazarse
    await pump(t, 676);
    expect(t.takeException(), isNull);
    expect(t.state<ScrollableState>(find.byType(Scrollable)).position.maxScrollExtent, 0);
    await pump(t, 668);
    expect(t.state<ScrollableState>(find.byType(Scrollable)).position.maxScrollExtent, greaterThan(0));
  });

  testWidgets('barra al costado: sin desbordes con alturas cortas', (t) async {
    for (final h in [200.0, 400.0, 800.0]) {
      await pump(t, 300, h: h, vertical: true);
      expect(t.takeException(), isNull, reason: 'alto $h');
    }
  });

  testWidgets('ancho intermedio (736 dp) entra sin desplazarse', (t) async {
    await pump(t, 736);
    expect(t.takeException(), isNull);
    final scroll = t.state<ScrollableState>(find.byType(Scrollable));
    expect(scroll.position.maxScrollExtent, 0);
  });

  testWidgets('con los 8 botones de herramienta, a 766 dp entra sin desplazarse', (t) async {
    await pump(t, 766, clip: true);
    expect(t.takeException(), isNull);
    final scroll = t.state<ScrollableState>(find.byType(Scrollable));
    expect(scroll.position.maxScrollExtent, 0);
  });

  testWidgets('orden de las herramientas: pen, hl, paint, laser, shape, text, select, title', (t) async {
    await pump(t, 900);
    const orden = ['pen', 'hl', 'paint', 'laser', 'shape', 'text', 'select', 'title'];
    final xs = [for (final n in orden) t.getTopLeft(find.byKey(ValueKey('tool-$n'))).dx];
    for (var i = 1; i < xs.length; i++) {
      expect(xs[i], greaterThan(xs[i - 1]), reason: '${orden[i]} va después de ${orden[i - 1]}');
    }
  });

  testWidgets('no hay punto de grosor y con el láser el ancho no cambia', (t) async {
    await pump(t, 900);
    expect(find.byTooltip('Punta, grosor y opacidad'), findsNothing);
    final w0 = t.getSize(find.byType(EditorToolbar)).width;
    await pump(t, 900, tool: Tool.laser);
    expect(find.byTooltip('Punta, grosor y opacidad'), findsNothing);
    expect(t.getSize(find.byType(EditorToolbar)).width, w0);
  });

  testWidgets('herramientas escondidas no están en la barra (#72)', (t) async {
    await pump(t, 900, config: (ts) => ts.barHidden = {'laser', 'title'});
    expect(find.byKey(const ValueKey('tool-laser')), findsNothing);
    expect(find.byKey(const ValueKey('tool-title')), findsNothing);
    expect(find.byKey(const ValueKey('tool-pen')), findsOneWidget);
  });

  testWidgets('el orden de la barra sigue barOrder (#72)', (t) async {
    await pump(t, 900, config: (ts) => ts.barOrder = ts.barOrder.reversed.toList());
    final title = t.getRect(find.byKey(const ValueKey('tool-title'))).left;
    final pen = t.getRect(find.byKey(const ValueKey('tool-pen'))).left;
    expect(title, lessThan(pen));
  });

  testWidgets('con 2 herramientas escondidas la barra entra en 580 dp sin desplazarse (#72)', (t) async {
    await pump(t, 676 - 96, config: (ts) => ts.barHidden = {'laser', 'title'});
    expect(t.takeException(), isNull);
    expect(t.state<ScrollableState>(find.byType(Scrollable)).position.maxScrollExtent, 0);
  });

  int dividers(WidgetTester t) => find
      .byWidgetPredicate((w) => w.key is ValueKey && '${(w.key as ValueKey).value}'.startsWith('barDivider-'))
      .evaluate()
      .length;

  testWidgets('esconder los colores saca el bloque y un divisor', (t) async {
    await pump(t, 900);
    expect(find.byKey(const Key('barColors')), findsOneWidget);
    expect(dividers(t), 2);
    await pump(t, 900, config: (ts) => ts.barHidden = {'colors'});
    expect(find.byKey(const Key('barColors')), findsNothing);
    expect(find.byKey(const ValueKey('moreColors')), findsNothing);
    expect(find.byKey(const Key('barHistory')), findsOneWidget);
    expect(dividers(t), 1);
  });

  testWidgets('esconder deshacer saca deshacer, rehacer y el candado', (t) async {
    await pump(t, 900, config: (ts) => ts.barHidden = {'history'});
    expect(find.byKey(const Key('barHistory')), findsNothing);
    expect(find.byTooltip('Deshacer'), findsNothing);
    expect(find.byTooltip('Rehacer'), findsNothing);
    expect(find.byTooltip('Fijar el zoom'), findsNothing);
    expect(find.byKey(const Key('toolCustomize')), findsOneWidget);
    expect(dividers(t), 1);
  });

  testWidgets('el orden de los bloques sigue barOrder', (t) async {
    await pump(t, 1000, config: (ts) => ts.barOrder = ['history', ...ToolState.kBarTools.map((x) => x.name), 'colors']);
    final hist = t.getRect(find.byKey(const Key('barHistory'))).left;
    final pen = t.getRect(find.byKey(const ValueKey('tool-pen'))).left;
    final colors = t.getRect(find.byKey(const Key('barColors'))).left;
    expect(hist, lessThan(pen));
    expect(pen, lessThan(colors));
    expect(dividers(t), 2);
    expect(t.takeException(), isNull);
  });

  testWidgets('sin bloques ni divisores sobrantes; el engranaje queda al final', (t) async {
    await pump(t, 900, config: (ts) => ts.barHidden = {'colors', 'history'});
    expect(dividers(t), 0);
    final x = t.getRect(find.byKey(const Key('toolCustomize'))).left;
    expect(x, greaterThan(t.getRect(find.byKey(const ValueKey('tool-title'))).right - 1));
  });
}
