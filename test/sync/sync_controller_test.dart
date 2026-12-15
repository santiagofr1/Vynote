import 'dart:async';
import 'dart:io';
import 'dart:typed_data';
import 'dart:ui' show AppLifecycleState;

import 'package:apuntes/data/storage.dart';
import 'package:apuntes/sync/live_notebook.dart';
import 'package:apuntes/sync/remote_store.dart';
import 'package:apuntes/sync/sync_controller.dart';
import 'package:apuntes/sync/sync_engine.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_test/flutter_test.dart';

import '../helpers/fake_backend.dart';
import '../helpers/fake_remote_store.dart';

/// El planificador de la sincronización (cuándo corre una pasada), con reloj falso: la pasada real del motor se
/// reemplaza por una que cuenta y tarda [passTime] de reloj falso.
class _FakeLive implements LiveNotebook {
  @override
  String get id => 'n1';
  @override
  Set<String> get sheetIds => {};
  @override
  Future<bool> replaceSheet(String sheetId, Uint8List bytes, String expectDiskMd5) async => false;
  @override
  Future<bool> putNewSheetFile(String sheetId, Uint8List bytes) async => false;
  @override
  Future<bool> deleteSheetFile(String sheetId, String expectDiskMd5) async => false;
  @override
  Future<bool> applyNotebookJson(String text, String expectDiskMd5) async => false;
}

void main() {
  late SyncController c;
  late FakeAsync fa;
  late FakeBackend backend;
  var passes = 0, running = 0, maxRunning = 0;
  var passTime = const Duration(seconds: 1);
  Object? failWith;
  var waiting = <String>{};

  /// Arma el controlador conectado (la conexión corre dentro del reloj falso) y deja pasar la primera pasada.
  void setUp0(void Function() body) {
    passes = running = maxRunning = 0;
    passTime = const Duration(seconds: 1);
    failWith = null;
    waiting = {};
    fakeAsync((a) {
      fa = a;
      backend = FakeBackend(FakeRemoteStore());
      c =
          SyncController(store: Storage(root: Directory.systemTemp), backend: backend)
            ..passOverride = (s) async {
              passes++;
              running++;
              if (running > maxRunning) maxRunning = running;
              await Future<void>.delayed(passTime);
              running--;
              if (failWith != null) throw failWith!;
              return SyncReport()..remoteWaiting.addAll(waiting);
            };
      unawaited(c.connect());
      a.flushMicrotasks();
      a.elapse(const Duration(seconds: 2)); // la pasada de la conexión
      expect(passes, 1);
      body();
      c.dispose();
    });
  }

  void tick(int seconds) => fa.elapse(Duration(seconds: seconds));

  test('consulta cada 45 s sin cuadernos abiertos y cada 10 s con alguno abierto', () {
    setUp0(() {
      tick(42); // (ya pasaron 2 s de la conexión)
      expect(passes, 1, reason: 'sin nada abierto: a los 45 s recién');
      tick(4);
      expect(passes, 2);
      final live = _FakeLive();
      c.attachLive(live); // se abre un cuaderno: pasa a consultar cada 10 s
      final p = passes;
      tick(9);
      expect(passes, p, reason: 'a los 9 s todavía no');
      tick(3); // 10 s + lo que tarda la pasada
      expect(passes, p + 1);
      tick(10);
      expect(passes, p + 2);
      tick(10);
      expect(passes, p + 3);
      // se cierra: el próximo tick (el que ya estaba programado) reprograma a 45 s
      c.detachLive(live.id);
      tick(10);
      final q = passes;
      expect(q, p + 4);
      tick(40);
      expect(passes, q, reason: 'otra vez cada 45 s');
      tick(6);
      expect(passes, q + 1);
    });
  });

  test('con busyNotebooks (cuaderno abierto sin registrar) también consulta cada 10 s', () {
    setUp0(() {
      c.busyNotebooks = () => {'n1'};
      tick(46); // el tick largo que ya estaba programado
      final p = passes;
      expect(p, 2);
      tick(11);
      expect(passes, p + 1);
    });
  });

  test('detachLive con only: no saca a un editor más nuevo del mismo cuaderno', () {
    setUp0(() {
      final viejo = _FakeLive(), nuevo = _FakeLive();
      c.attachLive(viejo);
      c.attachLive(nuevo);
      c.detachLive('n1', only: viejo); // el viejo se cierra después de que el nuevo se anotó
      tick(11);
      final p = passes;
      tick(10);
      expect(passes, p + 1, reason: 'sigue habiendo un cuaderno abierto');
    });
  });

  test('una consulta periódica durante una pasada no encadena otra (pasadas más lentas que el intervalo)', () {
    setUp0(() {
      passTime = const Duration(seconds: 100); // más lenta que dos intervalos de consulta
      tick(45); // el tick largo: empieza la pasada 2
      expect(passes, 2);
      tick(100); // las consultas de 45 s y 90 s caen DURANTE la pasada: se descartan
      expect(passes, 2, reason: 'al terminar no arranca otra detrás');
      tick(36);
      expect(passes, 3, reason: 'la próxima consulta (a los 180 s) sí');
    });
  });

  test('syncNow(manual) se completa con UNA pasada aunque lleguen guardados sin parar (Actualizar no se cuelga)', () {
    setUp0(() {
      passTime = const Duration(seconds: 30);
      var done = false;
      unawaited(c.syncNow(manual: true).then((_) => done = true));
      // se sigue guardando cada 2 s: la racha de pasadas no termina
      for (var i = 0; i < 40 && !done; i++) {
        c.notifySaved();
        tick(2);
      }
      expect(done, isTrue, reason: 'terminó una pasada y se avisó, sin esperar el final de la racha');
      expect(passes, lessThanOrEqualTo(3));
    });
  });

  test('debounce: tras guardar espera 5 s desde el último guardado y hace UNA pasada', () {
    setUp0(() {
      c.notifySaved();
      expect(c.status, SyncStatus.pending);
      tick(3);
      c.notifySaved(); // sigue escribiendo: el reloj de 5 s arranca de nuevo
      tick(3);
      expect(passes, 1, reason: 'a los 6 s del primer guardado todavía no, el último fue hace 3 s');
      tick(3); // 6 s desde el último
      expect(passes, 2);
      tick(1);
      expect(c.status, SyncStatus.synced);
    });
  });

  test('espera máxima: escribiendo sin parar se sube a los 30 s del primer guardado', () {
    setUp0(() {
      for (var i = 0; i < 40; i++) {
        c.notifySaved();
        tick(1); // un guardado por segundo: el debounce de 5 s nunca vence
        if (i < 28) expect(passes, 1, reason: 'segundo $i');
      }
      expect(passes, greaterThanOrEqualTo(2), reason: 'a los 30 s se sube igual');
      expect(passes, lessThanOrEqualTo(3));
    });
  });

  test('consulta cada 45 s en primer plano y NO en segundo plano', () {
    setUp0(() {
      tick(46);
      expect(passes, 2);
      tick(45);
      expect(passes, 3);
      c.setForeground(false);
      final p = passes;
      tick(600);
      expect(passes, p, reason: 'en segundo plano no hay consultas periódicas');
    });
  });

  test('al volver a primer plano sincroniza enseguida y retoma las consultas', () {
    setUp0(() {
      c.setForeground(false);
      tick(300);
      final p = passes;
      c.setForeground(true);
      fa.flushMicrotasks();
      expect(passes, p + 1, reason: 'resumed dispara una pasada');
      tick(50);
      expect(passes, p + 2, reason: 'y vuelve la consulta periódica');
    });
  });

  test('al pasar a segundo plano con algo guardado sin subir, se sube ya', () {
    setUp0(() {
      c.notifySaved();
      c.setForeground(false);
      fa.flushMicrotasks();
      expect(passes, 2);
    });
  });

  test('nunca dos pasadas a la vez: lo que llega mientras corre se junta en UNA más', () {
    setUp0(() {
      passTime = const Duration(seconds: 10);
      final p = passes;
      unawaited(c.syncNow(manual: true));
      fa.flushMicrotasks();
      tick(2);
      c.syncNow(manual: true);
      c.syncNow(manual: true);
      c.notifySaved();
      tick(5); // el debounce vence con la pasada todavía en curso
      expect(maxRunning, 1);
      expect(passes, p + 1);
      tick(25); // (antes de la próxima consulta periódica)
      expect(maxRunning, 1, reason: 'jamás dos juntas');
      expect(passes, p + 2, reason: 'los pedidos de mientras se juntaron en una sola pasada más');
    });
  });

  test('backoff: 30 s, 1 min, 2 min... hasta 10 min; una pasada buena lo reinicia', () {
    setUp0(() {
      failWith = const RemoteOfflineException();
      var p = passes;
      unawaited(c.syncNow(manual: true));
      fa.flushMicrotasks();
      tick(1);
      expect(c.status, SyncStatus.offline);
      p = passes;
      // reintentos a 30 s, 60 s, 120 s, 240 s, 480 s, 600 s, 600 s
      var waited = 0;
      for (final d in [30, 60, 120, 240, 480, 600, 600]) {
        tick(d - 2); // todavía no
        expect(passes, p, reason: 'antes de $d s no reintenta');
        tick(2 + 1); // pasa el reintento (+ lo que tarda la pasada)
        waited += d;
        expect(passes, p + 1, reason: 'a los $d s reintenta');
        p = passes;
      }
      expect(waited, 30 + 60 + 120 + 240 + 480 + 600 + 600);
      // el poll y los guardados no rompen el retroceso
      c.notifySaved();
      tick(10);
      expect(passes, p, reason: 'en retroceso, ni el debounce ni el poll fuerzan otra pasada');
      // vuelve la red: "volver a primer plano" o "Sincronizar ahora" cortan la espera
      failWith = null;
      c.syncNow(manual: true);
      tick(2);
      expect(passes, p + 1);
      expect(c.failures, 0);
      expect(c.status, SyncStatus.synced);
    });
  });

  test('con error de red, al volver a primer plano reintenta ya (sin esperar el retroceso)', () {
    setUp0(() {
      failWith = const RemoteOfflineException();
      unawaited(c.syncNow(manual: true));
      tick(2);
      expect(c.status, SyncStatus.offline);
      c.setForeground(false);
      failWith = null;
      final p = passes;
      tick(3600);
      expect(passes, p, reason: 'en segundo plano no se reintenta');
      c.setForeground(true);
      tick(2);
      expect(passes, p + 1);
      expect(c.status, SyncStatus.synced);
    });
  });

  test('sesión vencida: queda desconectado y no programa nada', () {
    setUp0(() {
      failWith = const RemoteAuthException();
      unawaited(c.syncNow(manual: true));
      tick(2);
      expect(c.phase, SyncPhase.disconnected);
      expect(c.status, SyncStatus.expired, reason: 'el indicador no desaparece: avisa que hay que reconectar');
      final p = passes;
      tick(3600);
      expect(passes, p);
    });
  });

  test('sesión vencida: no se borra nada (signOut no se llama) y volver a conectar anda', () {
    setUp0(() {
      failWith = const RemoteAuthException();
      unawaited(c.syncNow(manual: true));
      tick(2);
      expect(c.phase, SyncPhase.disconnected);
      expect(c.errorKind, SyncError.authExpired);
      expect(backend.signOuts, 0);
      failWith = null;
      unawaited(c.connect());
      tick(3);
      expect(c.phase, SyncPhase.idle);
      expect(backend.signOuts, 0, reason: 'reconectar no pasa por signOut');
      expect(c.status, isNot(SyncStatus.expired));
      expect(c.status, anyOf(SyncStatus.synced, SyncStatus.syncing));
    });
  });

  test('status: signedOut recién creado sin sesión; off si el backend no está configurado', () {
    final c1 = SyncController(store: Storage(root: Directory.systemTemp), backend: FakeBackend(FakeRemoteStore()));
    expect(c1.status, SyncStatus.signedOut);
    c1.dispose();
    final c2 = SyncController(
      store: Storage(root: Directory.systemTemp),
      backend: FakeBackend(FakeRemoteStore(), configured: false),
    );
    expect(c2.status, SyncStatus.off);
    c2.dispose();
  });

  test('disconnect() olvida solo este dispositivo; disconnect(everywhere: true) revoca el acceso en Google', () {
    setUp0(() {
      unawaited(c.disconnect());
      tick(1);
      expect(backend.lastRevoke, isFalse);
      unawaited(c.connect());
      tick(3);
      unawaited(c.disconnect(everywhere: true));
      tick(1);
      expect(backend.lastRevoke, isTrue);
      expect(backend.signOuts, 2);
    });
  });

  test('los cambios de la nube que esperan por un cuaderno abierto se exponen y se limpian', () {
    setUp0(() {
      waiting = {'nb1'};
      unawaited(c.syncNow(manual: true));
      tick(2);
      expect(c.remoteWaiting, {'nb1'});
      waiting = {};
      unawaited(c.syncNow(manual: true));
      tick(2);
      expect(c.remoteWaiting, isEmpty);
    });
  });

  test('primer plano: en la PC una ventana sin foco o minimizada sigue consultando; en Android solo resumed', () {
    for (final st in [AppLifecycleState.resumed, AppLifecycleState.inactive, AppLifecycleState.hidden]) {
      expect(SyncController.isForegroundState(st, desktop: true), isTrue, reason: '$st en la PC');
    }
    expect(SyncController.isForegroundState(AppLifecycleState.paused, desktop: true), isFalse);
    expect(SyncController.isForegroundState(AppLifecycleState.resumed, desktop: false), isTrue);
    for (final st in [AppLifecycleState.inactive, AppLifecycleState.hidden, AppLifecycleState.paused]) {
      expect(SyncController.isForegroundState(st, desktop: false), isFalse, reason: '$st en Android');
    }
  });
}
