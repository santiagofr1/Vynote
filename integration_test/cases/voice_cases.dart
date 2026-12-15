// Casos de integración: voice. Los registra app_test.dart (un solo arranque de la app para todos).

import 'dart:io';

import 'package:apuntes/data/storage.dart';
import 'package:apuntes/features/editor/page_editor/page_editor.dart';
import 'package:apuntes/features/editor/platform/voice_recorder.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter_test/flutter_test.dart' hide testWidgets;
import 'package:material_ui/material_ui.dart';

import '../../test/helpers/fake_audio_source.dart';
import '../helpers.dart';
import '../tablet_sim.dart';

/// Registra los casos de voice.
void voiceTests() {
  testWidgets('grabar voz no bloquea: se puede escribir mientras graba y la etiqueta se mueve (issue #10)', (t) async {
    // el micrófono de verdad no se puede usar en un test: se pone uno falso en el único punto de extensión
    VoiceRecorder.sourceFactory = FakeAudioSource.new;
    addTearDown(() => VoiceRecorder.sourceFactory = RecordAudioSource.new);
    await start(t);
    await createNotebook(t, 'Voz');
    await t.tap(find.byKey(const Key('insert')));
    await settle(t);
    await t.tap(find.text('Grabación de voz'));
    await settle(t, 800);
    final ed = editor(t);
    expect(find.byType(AlertDialog), findsNothing, reason: 'ya no hay un diálogo que bloquee el cuaderno');
    final audio = ed.doc.items.values.single;
    expect(audio.type, 'audio');
    expect(audio.dur, 0);
    expect(find.byKey(const ValueKey('recordingChip')), findsOneWidget);
    expect(find.byKey(const ValueKey('recordingTime')), findsOneWidget);
    expect(find.byKey(const ValueKey('recordingDot')), findsOneWidget);

    // escribir con el teclado mientras graba
    await t.tap(find.byTooltip('Texto con teclado'));
    await settle(t, 600);
    final b = ed.doc.texts.values.single;
    await t.enterText(find.byKey(Key('para-${b.id}-0')), 'escribo mientras grabo');
    await settle(t, 400);
    expect(b.text, 'escribo mientras grabo');
    expect(find.byKey(const ValueKey('recordingChip')), findsOneWidget, reason: 'sigue grabando');

    // una segunda grabación no arranca
    await t.tap(find.byKey(const Key('insert')));
    await settle(t);
    await t.tap(find.text('Grabación de voz'));
    await settle(t, 600);
    expect(find.text('Ya hay una grabación en curso'), findsOneWidget);
    expect(ed.doc.items.values.length, 1);

    // la etiqueta se elige con el dedo y se mueve como cualquier elemento
    await t.tap(find.byTooltip('Lápiz · tocá de nuevo para opciones'));
    await settle(t);
    final p = docToScreen(t);
    final g0 = await t.startGesture(p(Offset(audio.x + 120, audio.y + 32)), kind: PointerDeviceKind.touch);
    await t.pump(const Duration(milliseconds: 50));
    await g0.up();
    await settle(t, 300);
    expect(ed.selI, {audio.id});
    final y0 = audio.y;
    final from = p(Offset(audio.x + 120, audio.y + 32));
    final g = await t.startGesture(from, kind: PointerDeviceKind.touch);
    for (var i = 1; i <= 10; i++) {
      await g.moveTo(from + Offset(0, 10.0 * i));
      await t.pump(const Duration(milliseconds: 16));
    }
    await g.up();
    await settle(t, 300);
    expect(audio.y, greaterThan(y0 + 40), reason: 'la etiqueta de grabación se movió');
    expect(find.byKey(const ValueKey('recordingChip')), findsOneWidget, reason: 'y sigue grabando');

    // parar con el botón de la etiqueta: queda un audio común con duración y el archivo final
    await t.tap(find.byKey(const ValueKey('recordingStop')));
    await settle(t, 1500);
    expect(find.byKey(const ValueKey('recordingChip')), findsNothing);
    expect(audio.dur, greaterThan(0));
    expect(File('${root.path}/media/${audio.file}').existsSync(), isTrue);
    expect(File('${root.path}/media/${audio.file}.tmp').existsSync(), isFalse);

    // volver y entrar: quedó guardado donde se lo movió
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1500);
    final nb = await savedNotebook('Voz');
    final st = Storage(root: root);
    await st.init();
    final saved = (await st.loadNotebook(nb)).items.values.single;
    expect(saved.dur, audio.dur);
    expect(saved.y, closeTo(audio.y, .01));
  });

  testWidgets('indicador de grabación: parar, cancelar y renombrar audios (issue #14)', (t) async {
    VoiceRecorder.sourceFactory = FakeAudioSource.new;
    addTearDown(() => VoiceRecorder.sourceFactory = RecordAudioSource.new);
    await start(t);
    await createNotebook(t, 'Indicador');
    final ed = editor(t);
    Future<void> record() async {
      await t.tap(find.byKey(const Key('insert')));
      await settle(t);
      await t.tap(find.text('Grabación de voz'));
      await settle(t, 800);
    }

    // grabar: aparece el indicador con el nombre; parar desde él guarda "Audio 1"
    expect(find.byKey(const ValueKey('recIndicator')), findsNothing);
    await record();
    expect(find.byKey(const ValueKey('recIndicator')), findsOneWidget);
    expect(find.textContaining('Grabando · Audio 1'), findsWidgets);
    await t.tap(find.byKey(const ValueKey('recIndicatorStop')));
    await settle(t, 1500);
    expect(find.byKey(const ValueKey('recIndicator')), findsNothing);
    final first = ed.doc.items.values.single;
    expect(first.text, 'Audio 1');
    expect(first.dur, greaterThan(0));
    expect(find.textContaining('Audio 1 ·'), findsOneWidget);

    // grabar otro (Audio 2) y cancelarlo desde el indicador: no queda elemento ni archivo
    await record();
    expect(find.textContaining('Grabando · Audio 2'), findsWidgets);
    await t.tap(find.byKey(const ValueKey('recIndicatorCancel')));
    await settle(t, 1500);
    expect(find.byKey(const ValueKey('recIndicator')), findsNothing);
    expect(ed.doc.items.values.single.id, first.id);
    expect(Directory('${root.path}/media').listSync().length, 1);

    // renombrar el primero desde la barrita de la selección
    ed.sel.replace(items: [first.id]);
    ed.refresh();
    await settle(t);
    await t.tap(find.text('Renombrar'));
    await settle(t);
    await t.enterText(find.byKey(const Key('askText')), 'Clase 3');
    await t.tap(find.byKey(const Key('askOk')));
    await settle(t);
    expect(first.text, 'Clase 3');
    expect(find.textContaining('Clase 3 ·'), findsOneWidget);

    // volver: se guarda (sin esto el guardado pendiente escribe cuando el test siguiente ya borró la carpeta)
    await t.tap(find.byKey(const Key('back')));
    await settle(t, 1500);
    final st = Storage(root: root);
    await st.init();
    final saved = (await st.loadNotebook(await savedNotebook('Indicador'))).items;
    expect(saved[first.id]?.text, 'Clase 3', reason: 'el nombre quedó guardado');
  });
}
