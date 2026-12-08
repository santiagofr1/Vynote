import '../data/storage.dart';
import '../sync/background_sync.dart';
import '../sync/google_auth.dart';
import '../sync/google_config.dart';
import '../sync/sync_backend.dart';
import '../sync/sync_controller.dart';
import '../sync/sync_crypto.dart';
import '../sync/sync_lock.dart';

/// Arma la sincronización para la biblioteca: así la pantalla no conoce Google, WorkManager ni el candado.
/// [backend] null = Google (los tests pasan uno falso).
class SyncSetup {
  SyncSetup(this.store, {this.backend});
  final Storage store;
  final SyncBackend? backend;

  /// Qué falta configurar de la cuenta (sin Google configurado la hoja de sync avisa qué falta).
  String get missingConfig => backend?.missingConfig ?? GoogleConfig.missing;

  /// El controlador de la sync. [poll] / [debounce] null = por defecto (los tests pasan un solo intervalo corto).
  SyncController create({Duration? poll, Duration? debounce}) => SyncController(
    store: store,
    backend: backend ?? GoogleBackend(),
    crypto: SyncCrypto(store: store),
    pollInterval: poll ?? const Duration(seconds: 45),
    openPollInterval: poll ?? const Duration(seconds: 10),
    debounce: debounce ?? const Duration(seconds: 5),
  );

  /// Segundo plano (solo Android): candado y marcas con la tarea de WorkManager, interruptor de las preferencias y
  /// registro/cancelación de la tarea (con un `backend` de prueba no se toca WorkManager).
  void setupBackground(SyncController sync, Map? prefs, {required void Function() onChanged}) {
    if (!BackgroundSync.supported) return;
    sync
      ..backgroundSupported = true
      ..backgroundEnabled = bgSyncEnabled(prefs)
      ..lock = SyncLock(store.dir)
      ..marks = SyncMarks(store.dir)
      ..onBackgroundChanged = onChanged
      ..onBackgroundToggled = ((v) => store.savePrefs({kBgSyncPref: v}));
    if (backend == null) {
      sync.applyBackground = (wanted) => wanted ? BackgroundSync.ensureRegistered() : BackgroundSync.cancel();
    }
  }
}
