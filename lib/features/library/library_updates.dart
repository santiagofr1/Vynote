part of 'library_screen.dart';

/// Búsqueda de actualizaciones de la app (automática al abrir y a mano).
extension _LibraryUpdates on _LibraryState {
  /// Búsqueda automática al abrir: solo Android release, si está activada y pasaron 24 h. No bloquea nada.
  Future<void> _autoUpdateCheck() async {
    if (!Updates.autoSupported() || !updPrefs.due(DateTime.now())) return;
    final r = await Updates.check();
    if (r.failed) return; // sin info: en silencio, se reintenta en la próxima apertura
    updPrefs.lastCheck = DateTime.now().millisecondsSinceEpoch;
    await store.savePrefs(updPrefs.toJson());
    final u = r.update;
    if (u == null || u.version.toString() == updPrefs.skipped || !mounted) return;
    await _offer(u);
  }

  Future<void> _offer(UpdateInfo u) async {
    AppVersion? installed;
    try {
      installed = await Updates.installed();
    } catch (_) {
      // sin versión instalada: se ofrece igual
    }
    if (!mounted) return;
    await offerUpdate(
      context,
      u,
      installed: installed,
      onSkip: () async {
        updPrefs.skipped = u.version.toString();
        await store.savePrefs(updPrefs.toJson());
      },
    );
  }

  /// "Buscar actualizaciones" a mano: ignora el plazo de 24 h y la versión omitida.
  Future<void> manualUpdateCheck() async {
    snack(context, context.l10n.updateChecking, duration: const Duration(seconds: 2));
    final r = await Updates.check();
    if (!mounted) return;
    if (r.failed) {
      snack(context, context.l10n.updateCheckFailed);
      return;
    }
    updPrefs.lastCheck = DateTime.now().millisecondsSinceEpoch;
    await store.savePrefs(updPrefs.toJson());
    if (!mounted) return;
    if (r.update == null) {
      snack(context, context.l10n.updateUpToDate);
    } else {
      ScaffoldMessenger.of(context).hideCurrentSnackBar();
      await _offer(r.update!);
    }
  }
}
