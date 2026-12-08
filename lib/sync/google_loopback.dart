import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:crypto/crypto.dart';
import 'package:flutter/widgets.dart';
import 'package:googleapis_auth/auth_io.dart' as auth;
import 'package:http/http.dart' as http;

import 'remote_store.dart';

/// Piezas del login de Google por loopback (app instalada + PKCE), hechas a mano en vez de `clientViaUserConsent`
/// porque en Android hay que esperar a que la app vuelva a primer plano antes de canjear el código: con Chrome al
/// frente, Android le corta la red a la app (APP_BACKGROUND) y el POST al token endpoint falla.

const _kUnreserved = '0123456789-._~abcdefghijklmnopqrstuvwxyz ABCDEFGHIJKLMNOPQRSTUVWXYZ';

/// code_verifier de 128 caracteres del alfabeto sin reservados (RFC 7636).
String randomCodeVerifier([Random? rnd]) {
  final r = rnd ?? Random.secure();
  final alphabet = _kUnreserved.replaceAll(' ', '');
  return List.generate(128, (_) => alphabet[r.nextInt(alphabet.length)]).join();
}

/// code_challenge S256: base64url sin relleno del SHA-256 del verifier.
String codeChallengeS256(String verifier) =>
    base64UrlEncode(sha256.convert(ascii.encode(verifier)).bytes).replaceAll('=', '');

/// `state` aleatorio contra CSRF.
String randomState([Random? rnd]) {
  final r = rnd ?? Random.secure();
  final bytes = List.generate(24, (_) => r.nextInt(256));
  return base64UrlEncode(bytes).replaceAll('=', '');
}

/// URL de autorización. `prompt=consent` fuerza que Google siempre devuelva refresh token.
Uri buildAuthUrl({
  required String clientId,
  required String redirectUri,
  required List<String> scopes,
  required String codeVerifier,
  required String state,
}) => Uri.parse('https://accounts.google.com/o/oauth2/v2/auth').replace(
  queryParameters: {
    'client_id': clientId,
    'response_type': 'code',
    'redirect_uri': redirectUri,
    'scope': scopes.join(' '),
    'code_challenge': codeChallengeS256(codeVerifier),
    'code_challenge_method': 'S256',
    'access_type': 'offline',
    'prompt': 'consent',
    'state': state,
  },
);

/// Página que ve la persona en el navegador al terminar. En Android intenta volver sola a la app por `intent://`.
String loopbackDonePage({String? androidPackage, bool ok = true}) {
  final back = androidPackage == null ? null : 'intent://auth#Intent;scheme=vynote;package=$androidPackage;end';
  final title = ok ? 'Listo, volvé a Vynote / Done, go back to Vynote' : 'No se pudo conectar / Could not connect';
  return '<!doctype html><html><head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1">'
      '<title>Vynote</title>'
      '${back != null && ok ? '<meta http-equiv="refresh" content="1;url=$back"><script>setTimeout(function(){location.href="$back"},300)</script>' : ''}'
      '<style>body{font-family:sans-serif;text-align:center;margin:15vh 1em;color:#222}a{display:inline-block;margin-top:1.5em;padding:.8em 1.5em;background:#3b6ef5;color:#fff;border-radius:8px;text-decoration:none}</style>'
      '</head><body><h2>$title</h2>'
      '${ok ? '<p>Ya podés cerrar esta pestaña.<br>You can close this tab.</p>' : ''}'
      '${back != null && ok ? '<a href="$back">Volver a Vynote / Back to Vynote</a>' : ''}'
      '</body></html>';
}

/// Espera a que la app esté en primer plano ([AppLifecycleState.resumed]). [current] es el estado de ahora y [changes]
/// los cambios; se inyectan para poder probarlo sin binding.
Future<void> waitUntilResumed({
  required AppLifecycleState? Function() current,
  required Stream<AppLifecycleState> changes,
  Duration timeout = const Duration(minutes: 5),
}) async {
  if (current() == AppLifecycleState.resumed) return;
  try {
    await changes.firstWhere((s) => s == AppLifecycleState.resumed).timeout(timeout);
  } on TimeoutException {
    throw const RemoteException('Volvé a Vynote para terminar de conectar');
  }
}

/// Canje con hasta [tries] intentos si falla por red (al volver, la red puede tardar un instante en habilitarse).
Future<T> retryNetwork<T>(
  Future<T> Function() run, {
  int tries = 3,
  Duration wait = const Duration(seconds: 1),
}) async {
  for (var i = 1;; i++) {
    try {
      return await run();
    } on SocketException {
      if (i >= tries) rethrow;
    } on http.ClientException {
      if (i >= tries) rethrow;
    }
    await Future<void>.delayed(wait);
  }
}

typedef CodeExchange = Future<auth.AccessCredentials> Function(String code, String redirectUri, String codeVerifier);

/// Flujo completo: servidor loopback, navegador, espera de primer plano y canje. Devuelve las credenciales.
class LoopbackLogin {
  LoopbackLogin({
    required this.clientId,
    required this.scopes,
    required this.openBrowser,
    required this.exchange,
    this.androidPackage,
    this.requireForeground = false,
    this.lifecycleState,
    this.lifecycleChanges,
    this.timeout = const Duration(minutes: 5),
    this.retryWait = const Duration(seconds: 1),
  });

  final String clientId;
  final List<String> scopes;
  final Future<bool> Function(Uri url) openBrowser;
  final CodeExchange exchange;
  final String? androidPackage;

  /// En Android: no canjear hasta que la app esté en primer plano.
  final bool requireForeground;
  final AppLifecycleState? Function()? lifecycleState;
  final Stream<AppLifecycleState>? lifecycleChanges;
  final Duration timeout;
  final Duration retryWait;

  HttpServer? _server;
  Completer<void>? _cancelled;

  /// Corta el login en curso (cierra el servidor y la espera).
  void cancel() {
    final c = _cancelled;
    if (c != null && !c.isCompleted) c.complete();
    _server?.close(force: true);
  }

  Future<auth.AccessCredentials> run() async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    _server = server;
    final cancelled = _cancelled = Completer<void>();
    final redirect = 'http://127.0.0.1:${server.port}';
    final verifier = randomCodeVerifier();
    final state = randomState();
    final deadline = Stopwatch()..start();
    try {
      final url = buildAuthUrl(
        clientId: clientId,
        redirectUri: redirect,
        scopes: scopes,
        codeVerifier: verifier,
        state: state,
      );
      // se escucha antes de abrir el navegador, así no se pierde un redirect rápido
      final pending = _awaitCode(server, state, cancelled.future);
      unawaited(pending.then<void>((_) {}, onError: (_) {}));
      if (!await openBrowser(url)) throw const RemoteException('No se pudo abrir el navegador');
      final code = await pending.timeout(
        timeout,
        onTimeout: () => throw const RemoteException('Se venció el tiempo para conectar con Google. Probá de nuevo.'),
      );
      if (requireForeground) {
        final left = timeout - deadline.elapsed;
        await waitUntilResumed(
          current: lifecycleState ?? () => WidgetsBinding.instance.lifecycleState,
          changes: lifecycleChanges ?? StreamController<AppLifecycleState>().stream,
          timeout: left.isNegative ? Duration.zero : left,
        );
      }
      return await retryNetwork(() => exchange(code, redirect, verifier), wait: retryWait);
    } finally {
      _server = null;
      await server.close(force: true);
    }
  }

  Future<String> _awaitCode(HttpServer server, String state, Future<void> cancelled) async {
    final result = Completer<String>();
    unawaited(cancelled.then((_) {
      if (!result.isCompleted) result.completeError(const RemoteException('Conexión cancelada'));
    }));
    final sub = server.listen((req) async {
      final q = req.uri.queryParameters;
      // favicon y otros pedidos sueltos: no traen ni code ni error
      if (!q.containsKey('code') && !q.containsKey('error')) {
        req.response.statusCode = 404;
        await req.response.close();
        return;
      }
      String? fail;
      if (q['state'] != state) {
        fail = 'Respuesta de Google inválida (state distinto). Probá de nuevo.';
      } else if (q['error'] != null) {
        fail = 'Google rechazó el acceso: ${q['error']}';
      }
      req.response.headers.contentType = ContentType.html;
      req.response.write(loopbackDonePage(androidPackage: androidPackage, ok: fail == null));
      await req.response.close();
      if (result.isCompleted) return;
      if (fail != null) {
        result.completeError(RemoteException(fail));
      } else {
        result.complete(q['code']!);
      }
    });
    try {
      return await result.future;
    } finally {
      await sub.cancel();
    }
  }
}

/// Cambios de ciclo de vida de la app como stream (para [LoopbackLogin.lifecycleChanges]).
class AppLifecycleStream {
  AppLifecycleStream() {
    _listener = AppLifecycleListener(onStateChange: _c.add);
  }
  final _c = StreamController<AppLifecycleState>.broadcast();
  late final AppLifecycleListener _listener;
  Stream<AppLifecycleState> get stream => _c.stream;
  void dispose() {
    _listener.dispose();
    _c.close();
  }
}
