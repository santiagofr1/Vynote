part of 'notebook_screen.dart';

/// Grabación de voz dentro del cuaderno.
extension VoiceActions on NotebookScreenState {
  /// "Grabación de voz": empieza a grabar y pone YA el audio en la hoja visible como etiqueta "Grabando" (un elemento común:
  /// se mueve, se elige, se deshace). Se sigue escribiendo mientras graba; para con el botón de la etiqueta (ver [stopVoice]).
  Future<void> _startVoice() async {
    if (recorder.busy) {
      if (mounted) snack(context, context.l10n.notebookRecordingBusy);
      return;
    }
    final it = makeAudioItem(
      '${newId('m')}.m4a',
      0,
      name: nextAudioName(doc!.items.values, prefix: context.l10n.audioPrefix),
    );
    try {
      await recorder.start(it.id, it.file!);
    } on VoiceException catch (e) {
      if (mounted) snack(context, errText(context.l10n, e));
      return;
    }
    final ed = editorKey.currentState;
    if (!mounted || ed == null) {
      await recorder.discard();
      return;
    }
    ed.insertItem(it, onInserted: () => recorder.inserted = true);
  }

  /// Cancela la grabación (X del indicador): tira lo grabado y saca el audio de la hoja sin dejar rastro en el historial
  /// (ver [PageEditor.removeItemForgetting]).
  Future<void> cancelVoice() async {
    final id = recorder.itemId;
    if (id == null) return;
    await recorder.discard();
    editorKey.currentState?.removeItemForgetting(id);
  }

  /// Para la grabación: renombra el archivo, le pone la duración al elemento, marca la hoja sucia y guarda.
  /// No hace nada si no había una grabación.
  Future<void> stopVoice() async {
    final res = await recorder.stop();
    if (res == null) return;
    final ed = editorKey.currentState;
    if (ed != null && ed.setAudioDuration(res.itemId, res.ms)) return; // ya avisó que cambió (guarda en 600 ms)
    final it = doc?.items[res.itemId];
    if (it == null) {
      unawaited(deleteQuietly(store.media(res.file))); // el elemento ya no está: el audio tampoco
      return;
    }
    // sin editor (el cuaderno se está cerrando): se le pone la duración al elemento y se guarda ya
    doc!.markDirtyElement(it);
    it.dur = res.ms;
    doc!.markDirtyElement(it);
    _dirty = true;
    await _flush();
  }

  /// El cuaderno se cierra (dispose) con una grabación en curso.
  Future<void> _closeVoice() async {
    try {
      if (_deleted) {
        await recorder.discard();
      } else {
        await stopVoice();
      }
    } finally {
      recorder.dispose();
    }
  }
}
