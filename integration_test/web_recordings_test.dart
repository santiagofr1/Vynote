// Grabaciones de pantalla para el sitio web (site/media/): la app REAL en la PC (Linux) simulando la tablet, con
// punteros de lápiz de verdad (nada de tinta pintada a mano). Lo corre tool/grabar_videos_web.sh dentro de Xvfb,
// que filma la ventana entre los marcadores `REC START <escena>` y `REC STOP <escena>` que imprime este test.
//   Escena "writing":    escribir a mano `Snell's law: n1 sin θ1 = n2 sin θ2` con el lápiz azul.
//   Escena "pdf-shapes": resaltar un enunciado de un PDF, responder a mano y encerrar la respuesta (círculo limpio).

import 'dart:io';
import 'dart:math';

import 'package:apuntes/app/app.dart';
import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/data/media_import.dart';
import 'package:apuntes/data/storage.dart';
import 'package:apuntes/features/editor/page_editor/page_editor.dart';
import 'package:apuntes/features/editor/page_editor/pdf_page_image.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:integration_test/integration_test.dart';
import 'package:material_ui/material_ui.dart';

import 'hershey_script.dart';
import 'screenshots_data.dart';
import 'tablet_sim.dart';

/// Carpeta donde tool/grabar_videos_web.sh avisa que terminó de codificar una escena (vacío = no se espera).
const _ack = String.fromEnvironment('REC_ACK');

const _escena = String.fromEnvironment('ESCENA'); // vacío = las dos; `writing` o `pdf-shapes` para probar una sola

void main() {
  final binding = IntegrationTestWidgetsFlutterBinding.ensureInitialized();
  // dibuja de verdad en la ventana (si no, queda el cartel "Test starting..." y no hay nada que filmar)
  binding.framePolicy = LiveTestWidgetsFlutterBindingFramePolicy.fullyLive;

  Future<void> settle(WidgetTester t, [int ms = 400]) async {
    for (var i = 0; i < ms ~/ 50; i++) {
      await t.pump(const Duration(milliseconds: 50));
      await Future<void>.delayed(const Duration(milliseconds: 20));
    }
  }

  void mark(String s) {
    // ignore: avoid_print
    print(s);
  }

  /// Espera (hasta 3 min) a que el script termine de codificar la escena [name].
  Future<void> esperarCodificado(WidgetTester t, String name) async {
    if (_ack.isEmpty) return;
    final f = File('$_ack/ack-$name');
    final end = DateTime.now().add(const Duration(minutes: 3));
    while (!f.existsSync() && DateTime.now().isBefore(end)) {
      await Future<void>.delayed(const Duration(milliseconds: 200));
      await t.pump();
    }
  }

  PageEditorState editor(WidgetTester t) => t.state<PageEditorState>(find.byType(PageEditor));

  /// Documento -> pantalla (el Listener de las capas mide exactamente la hoja: ancho kW * escala).
  Offset Function(Offset) docToScreen(WidgetTester t) {
    final ed = editor(t);
    final layers = find
        .descendant(of: find.byType(PageEditor), matching: find.byType(Listener))
        .evaluate()
        .map((e) => e.renderObject as RenderBox)
        .firstWhere((b) => b.hasSize && (b.size.width - kW * ed.scale).abs() < .5);
    return (Offset p) => layers.localToGlobal(p * ed.scale);
  }

  var nextPointer = 900;

  void send(WidgetTester t, HitTestResult hit, PointerEvent e) =>
      // ignore: invalid_use_of_protected_member
      t.binding.withPointerEventSource(TestBindingEventSource.test, () => t.binding.dispatchEvent(e, hit));

  /// Un trazo de lápiz de verdad, en tiempo real (~16 ms por punto) y con presión. [pts] son (x, y, presión 0..1) en
  /// pantalla. Con [holdMs] el lápiz se queda quieto apoyado ese tiempo (para que la app convierta la figura).
  Future<void> penStroke(WidgetTester t, List<(Offset, double)> pts, {int holdMs = 0, double speed = 900}) async {
    final id = nextPointer++;
    PointerEvent ev(Type k, Offset p, double pr) => switch (k) {
      const (PointerDownEvent) => PointerDownEvent(
        pointer: id,
        kind: PointerDeviceKind.stylus,
        position: p,
        pressure: pr,
        pressureMin: 0,
        pressureMax: 1,
      ),
      const (PointerMoveEvent) => PointerMoveEvent(
        pointer: id,
        kind: PointerDeviceKind.stylus,
        position: p,
        pressure: pr,
        pressureMin: 0,
        pressureMax: 1,
      ),
      _ => PointerUpEvent(pointer: id, kind: PointerDeviceKind.stylus, position: p),
    };
    // largo acumulado de cada punto: el lápiz avanza a [speed] px lógicos por segundo, en tiempo real
    final cum = <double>[0];
    for (var i = 1; i < pts.length; i++) {
      cum.add(cum.last + (pts[i].$1 - pts[i - 1].$1).distance);
    }
    // se despachan directo a lo que tocó el lápiz al apoyarse (sin pasar por handlePointerEvent: el binding en vivo
    // dibujaría una mira sobre la pantalla)
    final hit = t.hitTestOnBinding(pts.first.$1);
    send(t, hit, ev(PointerDownEvent, pts.first.$1, pts.first.$2));
    await t.pump();
    final sw = Stopwatch()..start();
    var i = 1;
    while (i < pts.length) {
      await Future<void>.delayed(const Duration(milliseconds: 4));
      final d = sw.elapsedMicroseconds / 1e6 * speed;
      while (i < pts.length && cum[i] <= d) {
        send(t, hit, ev(PointerMoveEvent, pts[i].$1, pts[i].$2));
        i++;
      }
    }
    final end = DateTime.now().add(Duration(milliseconds: holdMs));
    while (DateTime.now().isBefore(end)) {
      await Future<void>.delayed(const Duration(milliseconds: 40));
    }
    send(t, hit, ev(PointerUpEvent, pts.last.$1, 0));
  }

  /// Escribe [strokes] (en coordenadas de hoja, de handwrite) con el lápiz; pausa corta entre palabras (cuando el
  /// próximo trazo arranca bien a la derecha del anterior). La velocidad se calcula para que todo dure ~[secs].
  Future<void> writeStrokes(
    WidgetTester t,
    List<Stroke> strokes,
    Offset Function(Offset) p, {
    double secs = 3.2,
  }) async {
    final ordered = [...strokes]..sort((a, b) => a.bounds.left.compareTo(b.bounds.left));
    final lines = <List<(Offset, double)>>[
      for (final s in ordered)
        [for (var i = 0; i + 2 < s.pts.length; i += 3) (p(Offset(s.pts[i], s.pts[i + 1])), s.pts[i + 2])],
    ].where((l) => l.length >= 2).toList();
    var total = 0.0;
    for (final l in lines) {
      for (var i = 1; i < l.length; i++) {
        total += (l[i].$1 - l[i - 1].$1).distance;
      }
    }
    final speed = (total / secs).clamp(40.0, 1800.0);
    mark('velocidad del lápiz: ${speed.round()} px/s sobre ${total.round()} px');
    Offset? lastEnd;
    for (final pts in lines) {
      if (lastEnd != null && pts.first.$1.dx - lastEnd.dx > 14) {
        await Future<void>.delayed(Duration(milliseconds: 150 + Random(pts.length).nextInt(100)));
      }
      await penStroke(t, pts, speed: speed);
      lastEnd = pts.last.$1;
    }
  }

  Future<void> hold(WidgetTester t, int ms) async {
    final end = DateTime.now().add(Duration(milliseconds: ms));
    while (DateTime.now().isBefore(end)) {
      await Future<void>.delayed(const Duration(milliseconds: 40));
      await t.pump();
    }
  }

  testWidgets('grabaciones del sitio', (t) async {
    forceLocale(t, const Locale('en', 'US'));
    simulateTablet(t);
    await loadRoboto();
    debugDefaultTargetPlatformOverride = TargetPlatform.android;
    final root = await Directory.systemTemp.createTemp('apuntes_videos');
    try {
      final s = Storage(root: root);
      await s.init();
      await seedLibrary(s);
      await seedExtras(s);

      await t.pumpWidget(ApuntesApp(root: root));
      await settle(t, 3000);

      // ---------------- escena 1: escribir a mano ----------------
      if (_escena.isEmpty || _escena == 'writing') {
      await t.tap(find.byKey(Key('nb-$nbPhysics')));
      await settle(t, 3500);
      // el lápiz ya es la herramienta de entrada (tocarlo de nuevo abriría sus opciones): solo se elige el azul
      await t.tap(find.byKey(const ValueKey('fav-1'))); // azul
      await settle(t, 1200);
      {
        final p = docToScreen(t);
        final strokes = handwrite(
          "Snell's law: n_1 sin θ_1 = n_2 sin θ_2",
          const Offset(150, 1060),
          size: 1.45,
          color: '#1d4ed8',
          rnd: Random(11),
          maxWidth: 790,
        );
        mark('REC START writing');
        await writeStrokes(t, strokes, p);
        await hold(t, 1200);
        mark('REC STOP writing');
        await esperarCodificado(t, 'writing');
        expect(editor(t).doc.strokes.length, greaterThan(20));
      }
      await t.tap(find.byKey(const Key('back')));
      await settle(t, 1500);
      }

      // ---------------- escena 2: PDF, resaltador, respuesta y círculo ----------------
      if (_escena.isEmpty || _escena == 'pdf-shapes') {
      final pdfBytes = (await t.runAsync(buildPracticePdf))!;
      final savedPick = Pickers.pdf;
      Pickers.pdf = () async => (pdfBytes, nbWorksheet);
      try {
        await t.pumpWidget(ApuntesApp(key: UniqueKey(), root: root)); // biblioteca nueva, sin el scroll de antes
        await settle(t, 2500);
        final f = find.byKey(Key('nb-$nbWorksheet'));
        await t.ensureVisible(f);
        await settle(t, 300);
        await t.tap(f);
        await settle(t, 3500);
        await t.tap(find.byKey(const Key('insert')));
        await settle(t);
        await t.tap(find.text('PDF'));
        final sw = Stopwatch()..start();
        while (editor(t).doc.sheetCount < 3 && sw.elapsedMilliseconds < 10000) {
          await Future<void>.delayed(const Duration(milliseconds: 20));
          await t.pump();
        }
        await settle(t, 800);
        final shown = find.descendant(of: find.byType(PdfPageImage), matching: find.byType(RawImage));
        final sw2 = Stopwatch()..start();
        while (shown.evaluate().isEmpty && sw2.elapsedMilliseconds < 5000) {
          await Future<void>.delayed(const Duration(milliseconds: 50));
          await t.pump();
        }
        await settle(t, 5500); // que se vaya el aviso "2 hojas importadas"
        final p = docToScreen(t);
        // el PDF es un elemento de la hoja: de sus puntos (A4, 595 x 842) a unidades de la hoja
        final pdf = editor(t).doc.items.values.firstWhere((i) => i.type == 'pdf');
        final k = pdf.w / 595;
        final top = pdf.y + practiceTop[2]! * k; // enunciado 2 (límite de sen(x)/x)

        mark('REC START pdf-shapes');
        // resaltador amarillo recorriendo el enunciado, de izquierda a derecha, con un leve temblor
        await t.tap(find.byKey(const ValueKey('tool-hl')));
        await settle(t, 400);
        final hy = top + 7 * k;
        final r = Random(3);
        await penStroke(t, [
          for (var x = pdf.x + 50 * k; x <= pdf.x + 270 * k; x += 6)
            (p(Offset(x, hy + sin(x / 30) * 1.2 + r.nextDouble() * .8)), .5),
        ], speed: 300);
        await settle(t, 300);
        // respuesta a mano, en azul, a la derecha del enunciado
        await t.tap(find.byKey(const ValueKey('tool-pen')));
        await settle(t, 200);
        await t.tap(find.byKey(const ValueKey('fav-1')));
        await settle(t, 400);
        final ans = handwrite('= 1', Offset(pdf.x + 330 * k, top + 22), size: 1.5, color: '#1d4ed8', rnd: Random(4));
        await writeStrokes(t, ans, p, secs: 1.8);
        await settle(t, 200);
        // círculo torcido alrededor de la respuesta; el lápiz queda quieto y la app lo vuelve círculo
        final box = ans.map((q) => q.bounds).reduce((a, b) => a.expandToInclude(b));
        final c = box.center, rad = max(box.width, box.height) * .5 + 22;
        final loop = <(Offset, double)>[];
        for (var i = 0; i <= 46; i++) {
          final a = -pi * .6 + 2 * pi * i / 44;
          final wob = 1 + .03 * sin(i * .45) + .015 * sin(i * 1.3);
          loop.add((p(c + Offset(cos(a), sin(a)) * rad * wob), .6));
        }
        await penStroke(t, loop, holdMs: 900, speed: 230);
        expect(editor(t).doc.strokes.length, greaterThan(2));
        await settle(t, 200);
        await hold(t, 1400);
        mark('REC STOP pdf-shapes');
        await esperarCodificado(t, 'pdf-shapes');
      } finally {
        Pickers.pdf = savedPick;
      }
      }
      await t.pumpWidget(const SizedBox());
      await settle(t, 800);
    } finally {
      debugDefaultTargetPlatformOverride = null;
      if (await root.exists()) await root.delete(recursive: true);
    }
  });
}
