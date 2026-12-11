import 'dart:async';
import 'dart:ui' show AppLifecycleState;

import 'package:flutter/foundation.dart';

import '../core/log.dart';
import '../data/storage.dart';
import 'encrypted_remote_store.dart';
import 'live_notebook.dart';
import 'remote_store.dart';
import 'sync_backend.dart';
import 'sync_crypto.dart';
import 'sync_engine.dart';
import 'sync_lock.dart';
import 'sync_state.dart';

enum SyncPhase { notConfigured, disconnected, connecting, idle, syncing }

/// Lo que muestra el indicadorcito de la barra.
enum SyncStatus {
  /// La sincronización no está disponible en esta compilación (sin configurar): no se muestra nada.
  off,

  /// Configurada pero sin cuenta de Google conectada.
  signedOut,

  /// La sesión de Google venció o se revocó: hay que volver a conectar.
  expired,

  /// Todo al día.
  synced,

  /// Hay una pasada en curso (o se está conectando).
  syncing,

  /// Hay cambios guardados que todavía no se subieron.
  pending,

  /// Sin red.
  offline,

  /// La última pasada falló.
  error,
}

/// Lo que ve la interfaz de la sincronización: conectar y desconectar, CUÁNDO sincronizar y el estado. Nunca lanza
/// errores hacia afuera: los deja en [error].
///
/// CUÁNDO SINCRONIZA (si está conectado):
///  - al abrir la app ([init]) y al volver a primer plano ([setForeground] true);
///  - poco después de guardar: [notifySaved] (lo llama la `Storage` al terminar un guardado) espera [debounce] desde el
///    último guardado, pero nunca más de [maxWait] desde el primero si se sigue escribiendo sin parar;
///  - cada [pollInterval] con la app en primer plano (una sola consulta barata a la API de cambios; si no hay nada nuevo
///    no se baja nada), y cada [openPollInterval] mientras haya algún cuaderno abierto en el editor (así lo que cambia otro
///    dispositivo se ve casi en vivo). En segundo plano NO hay consultas periódicas;
///  - al cerrar un cuaderno y con "Sincronizar ahora" (la biblioteca llama a [syncNow]).
/// NUNCA corren dos pasadas a la vez: un pedido que llega mientras corre una marca [_again] y se hace UNA pasada más al
/// terminar. Si una pasada falla (sin red, error del servidor) se espera con retroceso (backoff) 30 s, 1 min, 2 min…
/// hasta 10 min antes de reintentar; volver a primer plano o "Sincronizar ahora" lo reinician.
/// Los cuadernos abiertos en el editor ([busyNotebooks]) los maneja el motor: sube lo suyo y solo aplica lo de la nube a través
/// del editor ([attachLive]) cuando es seguro; el resto queda esperando (ver [SyncEngine]).
///
/// SEGUNDO PLANO (Android): una tarea de WorkManager sincroniza cada 15 min con la app cerrada (background_sync.dart).
/// Para no pisarse con ella, si hay [lock] cada pasada lo toma antes de empezar (si lo tiene la de fondo, espera
/// [lockRetry] y reintenta) y, con [marks], avisa que la app está en primer plano (la tarea de fondo no hace nada) y
/// deja anotados los cuadernos abiertos al pasar a segundo plano. Si la tarea de fondo bajó cambios, al volver se llama
/// a [onBackgroundChanged] para releer el disco. Ambos ([lock] y [marks]) son opcionales (los tests y Linux no los usan).
class SyncController extends ChangeNotifier {
  SyncController({
    required this.store,
    required this.backend,
    this.pollInterval = const Duration(seconds: 45),
    this.openPollInterval = const Duration(seconds: 10),
    this.debounce = const Duration(seconds: 5),
    this.maxWait = const Duration(seconds: 30),
    this.backoffBase = const Duration(seconds: 30),
    this.backoffMax = const Duration(minutes: 10),
    this.lockRetry = const Duration(seconds: 15),
    this.crypto,
  });
  final Storage store;
  final SyncBackend backend;
  final Duration pollInterval, openPollInterval, debounce, maxWait, backoffBase, backoffMax, lockRetry;

  /// Candado y marcas con la tarea de fondo (se arman cuando ya se conoce la carpeta de datos).
  SyncLock? lock;
  SyncMarks? marks;

  /// Si esta plataforma tiene sincronización en segundo plano (la pantalla muestra el interruptor solo si es true).
  bool backgroundSupported = false;

  /// Interruptor "Sincronizar en segundo plano" (por defecto encendido). Se carga de las preferencias.
  bool backgroundEnabled = true;

  /// Registra o cancela la tarea de fondo: se llama con `conectado && backgroundEnabled` cada vez que cambia alguna de
  /// las dos cosas.
  Future<void> Function(bool wanted)? applyBackground;

  /// Cambió el interruptor (para guardarlo en las preferencias).
  void Function(bool enabled)? onBackgroundToggled;

  /// La tarea de fondo bajó cambios desde la última vez: hay que volver a leer lo del disco.
  void Function()? onBackgroundChanged;

  /// Cifrado de extremo a extremo opcional (null: sin esa función). Ver sync_crypto.dart.
  final SyncCrypto? crypto;

  SyncPhase phase = SyncPhase.disconnected;
  String? account;
  DateTime? lastSync;
  String? error;

  /// Tipo y dato de [error] para mostrarlo traducido (solo vale mientras [error] no cambie).
  SyncError? errorKind;
  String? errorArg;

  /// Tipo y dato del último problema que devolvió una operación de cifrado (ver [enableEncryption]).
  SyncError? problemKind;
  String? problemArg;
  SyncReport? lastReport;
  int conflictCount = 0;

  /// Sin red / el servidor no responde (hay un reintento programado).
  bool offline = false;

  /// Cuadernos abiertos que tienen cambios de la nube sin aplicar (ver [SyncReport.remoteWaiting]).
  Set<String> remoteWaiting = const {};

  /// Ids de los cuadernos abiertos en el editor (el motor solo sube lo suyo, no les escribe).
  Set<String> Function() busyNotebooks = () => const {};

  // los editores abiertos que aceptan cambios de la nube en vivo (por id de cuaderno)
  final _live = <String, LiveNotebook>{};

  /// Un cuaderno se abrió en el editor y acepta cambios de la nube en vivo. Pasa a consultarse cada [openPollInterval].
  void attachLive(LiveNotebook l) {
    _live[l.id] = l;
    _startPolling();
  }

  /// El cuaderno [id] se cerró. Con [only], solo si el registrado es ese (un editor nuevo del mismo cuaderno ya pudo anotarse).
  void detachLive(String id, {LiveNotebook? only}) {
    if (only != null && !identical(_live[id], only)) return;
    _live.remove(id);
  }

  /// Se llama al terminar una pasada que cambió algo en el disco de acá (por ejemplo para releer el índice).
  void Function(SyncReport report)? onSynced;

  /// Solo para los tests con reloj falso: reemplaza la pasada real del motor.
  @visibleForTesting
  Future<SyncReport> Function(SyncSession s)? passOverride;

  SyncSession? _session;
  Timer? _debounceT, _maxWaitT, _pollT, _retryT, _lockT;
  Future<void>? _running;
  bool _again = false, _pending = false, _foreground = true, _disposed = false;
  int _fails = 0;

  bool get connected => _session != null;
  bool get syncing => phase == SyncPhase.syncing;
  bool get foreground => _foreground;

  /// Hay algo guardado que todavía no se subió (esperando el debounce o una pasada).
  bool get pending => _pending;

  /// Cuántos fallos seguidos lleva (0 = bien).
  int get failures => _fails;

  SyncStatus get status {
    if (!backend.configured) return SyncStatus.off;
    if (phase == SyncPhase.connecting) return SyncStatus.syncing;
    if (!connected) {
      return errorKind == SyncError.authExpired && error != null ? SyncStatus.expired : SyncStatus.signedOut;
    }
    if (syncing) return SyncStatus.syncing;
    if (offline) return SyncStatus.offline;
    if (error != null) return SyncStatus.error;
    if (_pending) return SyncStatus.pending;
    return SyncStatus.synced;
  }

  /// Se completa cuando no hay una pasada en curso.
  Future<void> whenIdle() async {
    while (_running != null) {
      await _running;
    }
  }

  void _set(SyncPhase p) {
    phase = p;
    _changed();
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  /// Al abrir la app: lee el estado guardado y retoma la sesión sin preguntar nada.
  Future<void> init() async {
    final st = await SyncState.load(store);
    lastSync = st.lastSync > 0 ? DateTime.fromMillisecondsSinceEpoch(st.lastSync) : null;
    conflictCount = st.conflictCount;
    unawaited(marks?.clearBusy()); // recién abierta: no hay cuadernos abiertos (puede quedar una marca vieja)
    unawaited(marks?.beatForeground());
    if (!backend.configured) {
      _set(SyncPhase.notConfigured);
      return;
    }
    try {
      final s = await backend.restore();
      if (s == null) {
        _set(SyncPhase.disconnected);
        return;
      }
      _attach(s);
      unawaited(syncNow());
    } catch (e) {
      _fail(e);
      _set(SyncPhase.disconnected);
    }
  }

  void _attach(SyncSession s) {
    _session = s;
    account = s.account;
    _fails = 0;
    offline = false;
    _startPolling();
    _set(SyncPhase.idle);
    _applyBackground();
  }

  void _applyBackground() {
    final f = applyBackground;
    if (f != null) unawaited(f(connected && backgroundEnabled).catchError((_) {}));
  }

  /// El usuario prendió o apagó el interruptor del segundo plano.
  void setBackgroundEnabled(bool v) {
    if (backgroundEnabled == v) return;
    backgroundEnabled = v;
    onBackgroundToggled?.call(v);
    _applyBackground();
    _changed();
  }

  void _startPolling() {
    _pollT?.cancel();
    _pollT = null;
    if (_session == null || !_foreground) return;
    _schedulePoll();
  }

  /// Programa la próxima consulta: corta ([openPollInterval]) si hay algún cuaderno abierto, larga ([pollInterval]) si no.
  /// Se reprograma en cada tick, así el intervalo sigue a lo que esté abierto.
  void _schedulePoll() {
    _pollT?.cancel();
    final open = _live.isNotEmpty || busyNotebooks().isNotEmpty;
    _pollT = Timer(open ? openPollInterval : pollInterval, () {
      _pollT = null;
      if (_session == null || !_foreground || _disposed) return;
      unawaited(marks?.beatForeground());
      if (_retryT == null) _request(poll: true); // en retroceso se espera al reintento programado
      _schedulePoll();
    });
  }

  void _cancelTimers() {
    _debounceT?.cancel();
    _maxWaitT?.cancel();
    _pollT?.cancel();
    _retryT?.cancel();
    _lockT?.cancel();
    _debounceT = _maxWaitT = _pollT = _retryT = _lockT = null;
  }

  Future<void> connect() async {
    if (!backend.configured || phase == SyncPhase.connecting || syncing) return;
    error = null;
    _set(SyncPhase.connecting);
    try {
      _attach(await backend.signIn());
      unawaited(syncNow(manual: true));
    } catch (e) {
      _fail(e);
      _set(SyncPhase.disconnected);
    }
  }

  /// [everywhere] quita el acceso en Google: desconecta también los otros dispositivos.
  Future<void> disconnect({bool everywhere = false}) async {
    await whenIdle();
    _cancelTimers();
    _session = null;
    account = null;
    lastReport = null;
    error = null;
    offline = false;
    _pending = false;
    _fails = 0;
    remoteWaiting = const {};
    try {
      await crypto?.forget(); // la clave del cifrado no queda guardada en este dispositivo
      await backend.signOut(revoke: everywhere);
      await SyncState.clear(store); // la próxima conexión empieza de cero; los cuadernos de acá no se tocan
    } catch (e) {
      _fail(e);
    }
    lastSync = null;
    conflictCount = 0;
    _applyBackground();
    _set(SyncPhase.disconnected);
  }

  /// ¿Cuenta como primer plano para la sync? En Android/iOS solo `resumed`: el resto es la app tapada o por cerrarse, y
  /// de ahí se encarga la tarea de fondo. En la PC no hay tarea de fondo, y `inactive` (ventana sin foco) o `hidden`
  /// (minimizada) siguen siendo la app abierta: se sigue consultando hasta que se cierra.
  static bool isForegroundState(AppLifecycleState state, {required bool desktop}) => desktop
      ? state != AppLifecycleState.paused && state != AppLifecycleState.detached
      : state == AppLifecycleState.resumed;

  /// La app pasó a primer plano ([fg] true: sincroniza ya y retoma las consultas periódicas) o a segundo plano (corta las
  /// consultas periódicas; si hay algo guardado sin subir, se sube ahora porque Android puede cerrar la app).
  void setForeground(bool fg) {
    if (_foreground == fg) return;
    _foreground = fg;
    if (fg) {
      unawaited(marks?.clearBusy());
      unawaited(marks?.beatForeground());
    } else {
      unawaited(marks?.clearForeground());
      unawaited(marks?.writeBusy(busyNotebooks()));
    }
    if (_session == null) return;
    if (fg) {
      _startPolling();
      _resetBackoff();
      _request();
    } else {
      _pollT?.cancel();
      _pollT = null;
      if (_debounceT != null && _retryT == null) _fireAuto();
    }
  }

  /// Algo se guardó en disco (lo llama la `Storage`): programa una pasada [debounce] después del último guardado, y a
  /// lo sumo [maxWait] después del primero.
  void notifySaved() {
    if (_session == null || _disposed) return;
    final was = _pending;
    _pending = true;
    _debounceT?.cancel();
    _debounceT = Timer(debounce, _fireAuto);
    _maxWaitT ??= Timer(maxWait, _fireAuto);
    if (!was) _changed();
  }

  void _fireAuto() {
    _debounceT?.cancel();
    _maxWaitT?.cancel();
    _debounceT = _maxWaitT = null;
    if (_retryT != null) return; // en retroceso: lo levanta el reintento
    _request();
  }

  void _resetBackoff() {
    _retryT?.cancel();
    _retryT = null;
    _fails = 0;
  }

  /// Pide una pasada. [manual]: lo pidió el usuario (corta el retroceso). Devuelve cuando no queda nada en curso.
  /// Los pedidos que llegan mientras corre una pasada se juntan en UNA más.
  ///
  /// Con [manual] el futuro se completa cuando termina UNA pasada que empezó después de este pedido (no cuando se acaba la
  /// racha de pasadas: si siguen llegando guardados mientras sincroniza, la racha puede no terminar nunca y quien espera,
  /// como "Actualizar", se quedaría colgado).
  Future<void> syncNow({bool manual = false}) {
    if (_session == null) return Future.value();
    if (manual) {
      _resetBackoff();
    } else if (_retryT != null) {
      return _running ?? Future.value();
    }
    final next = manual ? _passAfterNow() : null;
    _request();
    return next ?? _running ?? Future.value();
  }

  // pasadas empezadas y terminadas, y quienes esperan a que termine la próxima en empezar (ver [syncNow])
  int _passesStarted = 0, _passesDone = 0;
  final _passWaiters = <(int, Completer<void>)>[];

  Future<void> _passAfterNow() {
    final c = Completer<void>();
    _passWaiters.add((_passesStarted + 1, c));
    return c.future;
  }

  void _releaseWaiters({bool all = false}) {
    for (final w in List.of(_passWaiters)) {
      if (all || w.$1 <= _passesDone) {
        _passWaiters.remove(w);
        if (!w.$2.isCompleted) w.$2.complete();
      }
    }
  }

  /// [poll]: lo pide la consulta periódica. Si ya hay una pasada en curso se descarta (no hace falta otra detrás: la próxima
  /// consulta mira de nuevo); si no, con pasadas más lentas que el intervalo de consulta la racha no terminaría nunca.
  void _request({bool poll = false}) {
    final s = _session;
    if (s == null || _disposed) return;
    if (_running != null) {
      if (!poll) _again = true;
      return;
    }
    _running = _loop(s).whenComplete(() => _running = null);
  }

  Future<void> _loop(SyncSession s) async {
    var ok = true;
    try {
      do {
        _again = false;
        _passesStarted++;
        ok = await _run(s);
        _passesDone++;
        _releaseWaiters();
      } while (_again && ok && _session != null && !_disposed);
    } finally {
      _releaseWaiters(all: true);
    }
  }

  Duration _delay() {
    var d = backoffBase * (1 << (_fails - 1).clamp(0, 20));
    if (d > backoffMax) d = backoffMax;
    return d;
  }

  void _failed(bool isOffline) {
    _fails++;
    offline = isOffline;
    _retryT?.cancel();
    _retryT = Timer(_delay(), () {
      _retryT = null;
      if (_foreground) _request(); // en segundo plano no se reintenta: se retoma al volver
    });
  }

  /// Una pasada con el candado tomado. Si lo tiene la tarea de fondo se reintenta en [lockRetry] (no cuenta como fallo).
  Future<bool> _run(SyncSession s) async {
    final l = lock;
    if (l == null) return _runLocked(s);
    if (!await l.tryAcquire()) {
      _lockT?.cancel();
      _lockT = Timer(lockRetry, () {
        _lockT = null;
        if (_foreground) _request();
      });
      return true;
    }
    try {
      // la tarea de fondo bajó cambios mientras la app no miraba: se relee el disco
      if (await marks?.takeBackgroundChanged() ?? false) onBackgroundChanged?.call();
      return await _runLocked(s);
    } finally {
      await l.release();
    }
  }

  /// Una pasada. Devuelve false si falló del todo (se programa el reintento).
  Future<bool> _runLocked(SyncSession s) async {
    // lo guardado hasta ahora entra en esta pasada (lo que se guarde durante ella vuelve a armar el debounce)
    _debounceT?.cancel();
    _maxWaitT?.cancel();
    _debounceT = _maxWaitT = null;
    _pending = false;
    error = null;
    _set(SyncPhase.syncing);
    try {
      final rep = await (passOverride?.call(s) ?? _enginePass(s));
      lastReport = rep;
      lastSync = DateTime.now();
      offline = false;
      _fails = 0;
      remoteWaiting = Set.of(rep.remoteWaiting);
      if (rep.errors.isNotEmpty) {
        error = '${rep.errors.length} archivo(s) no se pudieron sincronizar; se reintenta en la próxima pasada';
        errorKind = SyncError.filesFailed;
        errorArg = '${rep.errors.length}';
      }
      if (rep.localChanged) onSynced?.call(rep);
      _set(SyncPhase.idle);
      return true;
    } on CryptoLockedException catch (e) {
      _failWith(e); // falta la frase: no se reintenta solo, se pide en la pantalla de sincronización
      _set(SyncPhase.idle);
      return false;
    } on RemoteAuthException catch (e) {
      Log.w('sync', 'Google rechazó la sesión: ${e.message}');
      _failWith(e);
      _cancelTimers();
      _session = null;
      _pending = false;
      _applyBackground();
      _set(SyncPhase.disconnected);
      return false;
    } catch (e) {
      if (e is RemoteOfflineException) {
        error = null;
      } else {
        _fail(e);
      }
      _failed(e is RemoteOfflineException);
      _set(SyncPhase.idle);
      return false;
    }
  }

  Future<SyncReport> _enginePass(SyncSession s) async {
    for (var tries = 0; ; tries++) {
      try {
        final remote = await (crypto?.wrap(s.store) ?? Future.value(s.store));
        final rep = await SyncEngine(
          store,
          remote,
          busy: busyNotebooks,
          account: s.account,
          live: (id) => _live[id],
        ).sync();
        conflictCount = (await SyncState.load(store)).conflictCount;
        return rep;
      } on VaultChangedException {
        if (tries >= 2) rethrow;
        crypto?.invalidate(); // otro dispositivo cambió el cifrado: se vuelve a leer crypto.json y se repite
      }
    }
  }

  // ---------- cifrado (activar / desactivar / frase): corren solos, sin pasada en curso ----------

  /// Activa el cifrado de la nube con [passphrase]. Devuelve el error para mostrar (null: salió bien).
  Future<String?> enableEncryption(String passphrase) =>
      _cryptoOp((c, s) => c.enable(s.store, passphrase, (r) => _plainPass(s, r)));

  /// Desactiva el cifrado (deja la nube en claro otra vez).
  Future<String?> disableEncryption() => _cryptoOp((c, s) => c.disable(s.store, (r) => _plainPass(s, r)));

  /// Da la frase de una nube que ya estaba cifrada (otro dispositivo la activó).
  Future<String?> unlockEncryption(String passphrase) => _cryptoOp((c, s) => c.unlock(s.store, passphrase));

  Future<void> _plainPass(SyncSession s, RemoteStore r) =>
      SyncEngine(store, r, busy: busyNotebooks, account: s.account).sync();

  Future<String?> _cryptoOp(Future<void> Function(SyncCrypto c, SyncSession s) op) async {
    final c = crypto;
    if (c == null) return null;
    await whenIdle();
    final s = _session;
    problemKind = null;
    problemArg = null;
    if (s == null) {
      problemKind = SyncError.connectFirst;
      return 'Conectá con Google primero';
    }
    // la migración no se puede mezclar con una pasada de la tarea de fondo
    final l = lock;
    if (l != null && !await l.tryAcquire()) {
      problemKind = SyncError.backgroundBusy;
      return 'Hay una sincronización en segundo plano en curso; probá de nuevo en unos segundos';
    }
    final done = Completer<void>();
    _running = done.future; // los pedidos de pasada que lleguen mientras tanto esperan (_again)
    error = null;
    _set(SyncPhase.syncing);
    String? problem;
    try {
      await op(c, s);
    } catch (e) {
      problem = _msg(e);
      problemKind = e is RemoteException ? e.kind : SyncError.couldNotSync;
      problemArg = e is RemoteException ? e.arg : '$e';
      if (e is RemoteAuthException) {
        _failWith(e);
      }
    } finally {
      c.clearProgress();
      await l?.release();
      _running = null;
      done.complete();
    }
    _again = false;
    _set(SyncPhase.idle);
    if (_session != null) unawaited(syncNow(manual: true));
    return problem;
  }

  String _msg(Object e) => e is RemoteException ? e.message : 'No se pudo sincronizar: $e';

  /// Deja [e] en [error] (con su tipo, para mostrarlo traducido).
  void _fail(Object e) {
    error = _msg(e);
    if (e is RemoteException) {
      errorKind = e.kind;
      errorArg = e.arg;
    } else {
      errorKind = SyncError.couldNotSync;
      errorArg = '$e';
    }
  }

  void _failWith(RemoteException e) {
    error = e.message;
    errorKind = e.kind;
    errorArg = e.arg;
  }

  @override
  void dispose() {
    _disposed = true;
    _releaseWaiters(all: true);
    _cancelTimers();
    super.dispose();
  }
}
