// Ayudas comunes de los tests de integración (las usan los casos de cases/ y los corre app_test.dart).

import 'dart:convert';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:apuntes/app/app.dart';
import 'package:apuntes/core/domain/domain.dart';
import 'package:apuntes/data/storage.dart';
import 'package:apuntes/features/editor/page_editor/page_editor.dart';
import 'package:apuntes/platform/handwriting.dart';
import 'package:apuntes/platform/handwriting_mlkit.dart' show platformHandwriting;
import 'package:apuntes/platform/system_clipboard.dart';
import 'package:apuntes/shared/widgets/backgrounds.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:material_ui/material_ui.dart';

import 'tablet_sim.dart';

/// Carpeta temporal del test que está corriendo (la crea y la borra app_test.dart en setUp / tearDown).
late Directory root;

/// Mantener apretado de verdad: en la tablet `t.longPress` no espera tiempo real
/// y a veces suelta antes de los 500 ms del long-press.
Future<void> holdOn(WidgetTester t, Finder f) async {
  final g = await t.startGesture(t.getCenter(f));
  final end = DateTime.now().add(const Duration(milliseconds: 750));
  while (DateTime.now().isBefore(end)) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await t.pump();
  }
  await g.up();
  await t.pump();
}

/// Toca [f] esperando a que aparezca (hasta 3 s) y llevándolo a la vista (diálogos más altos que la pantalla).
Future<void> tapV(WidgetTester t, Finder f) async {
  for (var i = 0; i < 60 && f.evaluate().isEmpty; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
  await t.ensureVisible(f);
  await t.pump(const Duration(milliseconds: 100));
  await t.tap(f);
}

Future<void> settle(WidgetTester t, [int ms = 400]) async {
  for (var i = 0; i < ms ~/ 50; i++) {
    await t.pump(const Duration(milliseconds: 50));
  }
}

/// Elige un fondo o plantilla en Estilo de hoja: si no es de los que se ven siempre, abre antes el desplegable "Más".
Future<void> pickBg(WidgetTester t, String v) async {
  if (find.byKey(Key('bg-$v')).evaluate().isEmpty) {
    await tapV(t, find.byKey(Key(templates.any((x) => x.$1 == v) ? 'tplMore' : 'bgMore')));
    await settle(t, 300);
  }
  await tapV(t, find.byKey(Key('bg-$v')));
  await settle(t, 200);
}

/// En la PC, la pantalla de la tablet como se usa: horizontal y con la letra del sistema al 110 % (en Android, nada).
/// Un test que fije su propio tamaño lo hace DESPUÉS. El idioma del sistema siempre es español (en todas las
/// plataformas): los tests buscan textos en español.
void sim(WidgetTester t) {
  forceSpanish(t);
  if (!Platform.isAndroid) simulateTablet(t, physical: kTabletLandscape, textScale: kTabletTextScale);
}

/// Arranca la app. [handwriting]: crea el reconocedor de letra a mano (por defecto, el de la plataforma).
Future<void> start(WidgetTester t, {HandwritingRecognizer? Function()? handwriting}) async {
  sim(t);
  await t.pumpWidget(VynoteApp(root: root, handwriting: handwriting ?? platformHandwriting));
  await settle(t, 1500);
}

Future<void> createNotebook(WidgetTester t, String name) async {
  await t.tap(find.byKey(const Key('new')));
  await settle(t);
  await t.tap(find.byKey(const Key('newNotebook')));
  await settle(t);
  await t.enterText(find.byKey(const Key('askText')), name);
  await t.tap(find.byKey(const Key('askOk')));
  await settle(t, 1500);
}

PageEditorState editor(WidgetTester t) => t.state<PageEditorState>(find.byType(PageEditor));

/// centro de la hoja visible, en coordenadas de pantalla
Offset sheetCenter(WidgetTester t) => t.getCenter(find.byType(PageEditor));

Future<void> stylusLine(WidgetTester t, Offset a, Offset b) async {
  final g = await t.createGesture(kind: PointerDeviceKind.stylus);
  await g.down(a);
  for (var i = 1; i <= 12; i++) {
    await g.moveTo(Offset.lerp(a, b, i / 12)!);
    await t.pump(const Duration(milliseconds: 8));
  }
  await g.up();
  await settle(t, 200);
}

Future<void> openMore(WidgetTester t, String label) async {
  await t.tap(find.byKey(const Key('more')));
  await settle(t);
  await t.tap(find.text(label));
  await settle(t, 600);
}

Future<void> tapMoreIcon(WidgetTester t, String value) async {
  await t.tap(find.byKey(const Key('more')));
  await settle(t);
  await t.tap(find.byKey(Key('more-$value')));
  await settle(t, 600);
}

Future<Notebook> savedNotebook(String name) async {
  final s = Storage(root: root);
  await s.init();
  return (await s.loadIndex()).notebooks.firstWhere((n) => n.name == name);
}

Future<File> fakeImage(int w, int h) async {
  final rec = ui.PictureRecorder();
  ui.Canvas(rec).drawRect(Rect.fromLTWH(0, 0, w.toDouble(), h.toDouble()), Paint()..color = const Color(0xFF3B82F6));
  final img = await rec.endRecording().toImage(w, h);
  final png = await img.toByteData(format: ui.ImageByteFormat.png);
  final f = File('${root.path}/foto.png');
  await f.writeAsBytes(png!.buffer.asUint8List());
  return f;
}

/// Documento -> pantalla: el Listener de las capas mide exactamente la hoja (ancho kW * escala) y se
/// pregunta al render, así que cuenta escala y scroll (anda igual en la tablet vertical u horizontal).
Offset Function(Offset) docToScreen(WidgetTester t) {
  final ed = editor(t);
  final layers = find
      .descendant(of: find.byType(PageEditor), matching: find.byType(Listener))
      .evaluate()
      .map((e) => e.renderObject as RenderBox)
      .firstWhere((b) => b.hasSize && (b.size.width - kW * ed.scale).abs() < .5);
  return (Offset p) => layers.localToGlobal(p * ed.scale);
}

/// Arrastre de lápiz; [during] se evalúa con el lápiz todavía apoyado.
Future<void> stylusDrag(WidgetTester t, Offset a, Offset b, {void Function()? during}) async {
  final g = await t.startGesture(a, kind: PointerDeviceKind.stylus);
  for (var i = 1; i <= 10; i++) {
    await g.moveTo(Offset.lerp(a, b, i / 10)!);
    await t.pump(const Duration(milliseconds: 16));
  }
  during?.call();
  await g.up();
  await settle(t, 300);
}

Future<void> createFolder(WidgetTester t, String name) async {
  await t.tap(find.byKey(const Key('new')));
  await settle(t);
  await t.tap(find.byKey(const Key('newFolder')));
  await settle(t);
  await t.enterText(find.byKey(const Key('askText')), name);
  await t.tap(find.byKey(const Key('askOk')));
  await settle(t, 800);
}

// ---- pegar imagen del sistema (issue #32) ----
Future<void> mantenerVacio(WidgetTester t) async {
  final g = await t.startGesture(sheetCenter(t) + const Offset(0, 250));
  final end = DateTime.now().add(const Duration(milliseconds: 750));
  while (DateTime.now().isBefore(end)) {
    await Future<void>.delayed(const Duration(milliseconds: 50));
    await t.pump();
  }
  await g.up();
  await settle(t, 500);
}

void fakeClipboard(bool has, Uint8List? bytes) {
  final h = SystemClipboard.hasImage, r = SystemClipboard.readImage;
  SystemClipboard.hasImage = () async => has;
  SystemClipboard.readImage = () async => bytes;
  addTearDown(() {
    SystemClipboard.hasImage = h;
    SystemClipboard.readImage = r;
  });
}

// ---------------- links (issue #34) ----------------
/// Una raya de tinta, elegida con el lazo, y el diálogo de "Link" abierto con la barrita. Devuelve la raya.
Future<Stroke> selectInkForLink(WidgetTester t, Offset Function(Offset) p) async {
  await stylusLine(t, p(const Offset(200, 200)), p(const Offset(500, 200)));
  final ed = editor(t);
  final ink = ed.doc.strokes.values.single;
  await t.tap(find.byTooltip('Seleccionar'));
  await settle(t);
  await stylusDrag(t, p(const Offset(150, 150)), p(const Offset(550, 250)));
  expect(ed.sel.strokes, {ink.id});
  await t.tap(find.text('Link'));
  await settle(t);
  return ink;
}

// ---------------- lienzo infinito (issue #36) ----------------
/// Como [createNotebook] pero elige el tipo (por defecto Hojas, como el helper de siempre).
Future<void> createKindNotebook(WidgetTester t, String name, {required bool canvas}) async {
  await t.tap(find.byKey(const Key('new')));
  await settle(t);
  await t.tap(find.byKey(const Key('newNotebook')));
  await settle(t);
  await t.enterText(find.byKey(const Key('askText')), name);
  await t.tap(find.byKey(Key(canvas ? 'nbKindCanvas' : 'nbKindSheets')));
  await settle(t, 200);
  await t.tap(find.byKey(const Key('askOk')));
  await settle(t, 1500);
}

// ---------------- ajustes: idiomas ----------------
/// Abre Ajustes desde la biblioteca.
Future<void> openSettings(WidgetTester t) async {
  await t.tap(find.byKey(const Key('libraryMenu')));
  await settle(t, 600);
  await t.tap(find.byKey(const Key('settingsMenu')));
  await settle(t, 600);
}

/// Elige [value] en el diálogo de idiomas que abre [entry] (`settingsAppLanguage` / `settingsInkLanguage`).
Future<void> pickLanguage(WidgetTester t, String entry, String prefix, String value) async {
  await t.tap(find.byKey(Key(entry)));
  await settle(t, 400);
  await t.tap(find.byKey(Key('$prefix-$value')));
  await settle(t, 800);
}

Map prefsOf() => jsonDecode(File('${root.path}/prefs.json').readAsStringSync()) as Map;

/// Reconocimiento de letra de mentira: siempre lee [text].
class FakeHandwriting implements HandwritingRecognizer {
  final String text;
  FakeHandwriting(this.text);
  @override
  String tag = 'es';
  final deleted = <String>[];
  @override
  Future<void> deleteUnusedModels(String keepTag) async => deleted.add(keepTag);
  @override
  Future<bool> isModelReady() async => true;
  @override
  Future<bool> ensureModel() async => true;
  @override
  Future<String?> recognize(List<Stroke> strokes) async => text;
}
