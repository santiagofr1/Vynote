import 'dart:async';
import 'dart:io';

import 'package:apuntes/sync/google_loopback.dart';
import 'package:apuntes/sync/remote_store.dart';
import 'package:flutter/widgets.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:googleapis_auth/auth_io.dart' as auth;

void main() {
  // el binding de tests devuelve 400 a todo HttpClient; acá se necesita el real (solo contra 127.0.0.1)
  setUpAll(() => HttpOverrides.global = null);

  test('PKCE S256 contra el vector de la RFC 7636', () {
    expect(
      codeChallengeS256('dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk'),
      'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM',
    );
  });

  test('verifier y state con largo y alfabeto válidos', () {
    final v = randomCodeVerifier();
    expect(v.length, inInclusiveRange(43, 128));
    expect(RegExp(r'^[A-Za-z0-9\-._~]+$').hasMatch(v), isTrue);
    final s = randomState();
    expect(s.contains('='), isFalse);
    expect(s, isNot(randomState()));
  });

  test('URL de autorización con todos los parámetros', () {
    final u = buildAuthUrl(
      clientId: 'cid',
      redirectUri: 'http://127.0.0.1:5555',
      scopes: ['a', 'b'],
      codeVerifier: 'dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk',
      state: 'st',
    );
    final q = u.queryParameters;
    expect(u.host, 'accounts.google.com');
    expect(q['client_id'], 'cid');
    expect(q['response_type'], 'code');
    expect(q['redirect_uri'], 'http://127.0.0.1:5555');
    expect(q['scope'], 'a b');
    expect(q['code_challenge'], 'E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM');
    expect(q['code_challenge_method'], 'S256');
    expect(q['access_type'], 'offline');
    expect(q['prompt'], 'consent');
    expect(q['state'], 'st');
  });

  test('la página en Android trae el intent para volver a la app', () {
    final h = loopbackDonePage(androidPackage: 'io.x.y');
    expect(h, contains('intent://auth#Intent;scheme=vynote;package=io.x.y;end'));
    expect(loopbackDonePage(), isNot(contains('intent://')));
  });

  test('waitUntilResumed espera a resumed', () async {
    final c = StreamController<AppLifecycleState>();
    var done = false;
    final f = waitUntilResumed(current: () => AppLifecycleState.paused, changes: c.stream).then((_) => done = true);
    c.add(AppLifecycleState.inactive);
    await Future<void>.delayed(const Duration(milliseconds: 20));
    expect(done, isFalse);
    c.add(AppLifecycleState.resumed);
    await f;
    expect(done, isTrue);
  });

  test('waitUntilResumed vence con mensaje entendible', () {
    expect(
      waitUntilResumed(
        current: () => AppLifecycleState.paused,
        changes: StreamController<AppLifecycleState>().stream,
        timeout: const Duration(milliseconds: 20),
      ),
      throwsA(isA<RemoteException>()),
    );
  });

  test('retryNetwork reintenta y al tercero falla', () async {
    var n = 0;
    expect(await retryNetwork(() async => ++n < 3 ? throw const SocketException('x') : n, wait: Duration.zero), 3);
    n = 0;
    await expectLater(
      retryNetwork(() async => throw SocketException('x${++n}'), wait: Duration.zero),
      throwsA(isA<SocketException>()),
    );
    expect(n, 3);
  });

  test('el canje no corre hasta que la app vuelve a resumed', () async {
    final c = StreamController<AppLifecycleState>();
    var exchanged = false;
    String? gotRedirect;
    late LoopbackLogin login;
    login = LoopbackLogin(
      clientId: 'cid',
      scopes: ['s'],
      requireForeground: true,
      lifecycleState: () => AppLifecycleState.paused,
      lifecycleChanges: c.stream,
      openBrowser: (url) async {
        final redirect = Uri.parse(url.queryParameters['redirect_uri']!);
        // simula a Google: vuelve al servidor local con el state
        final cl = HttpClient();
        final req = await cl.getUrl(redirect.replace(queryParameters: {'code': 'abc', 'state': url.queryParameters['state']!}));
        final res = await req.close();
        expect(res.statusCode, 200);
        await res.drain<void>();
        cl.close();
        return true;
      },
      exchange: (code, redirect, verifier) async {
        exchanged = true;
        gotRedirect = redirect;
        expect(code, 'abc');
        return auth.AccessCredentials(auth.AccessToken('Bearer', 't', DateTime.utc(2100)), 'r', ['s']);
      },
    );
    final f = login.run();
    await Future<void>.delayed(const Duration(milliseconds: 300));
    expect(exchanged, isFalse);
    c.add(AppLifecycleState.resumed);
    final creds = await f;
    expect(exchanged, isTrue);
    expect(gotRedirect, startsWith('http://127.0.0.1:'));
    expect(creds.refreshToken, 'r');
  });

  test('state inválido, error de Google y cancelación tiran RemoteException', () async {
    Future<void> goes(Map<String, String> Function(String state) params) async {
      final login = LoopbackLogin(
        clientId: 'c',
        scopes: ['s'],
        exchange: (a, b, c) async => throw StateError('no debe canjear'),
        openBrowser: (url) async {
          final cl = HttpClient();
          final req = await cl.getUrl(Uri.parse(url.queryParameters['redirect_uri']!).replace(queryParameters: params(url.queryParameters['state']!)));
          await (await req.close()).drain<void>();
          cl.close();
          return true;
        },
      );
      await login.run();
    }

    await expectLater(goes((s) => {'code': 'x', 'state': 'otro'}), throwsA(isA<RemoteException>()));
    await expectLater(goes((s) => {'error': 'access_denied', 'state': s}), throwsA(isA<RemoteException>()));

    late LoopbackLogin l;
    l = LoopbackLogin(
      clientId: 'c',
      scopes: ['s'],
      exchange: (a, b, c) async => throw StateError('no'),
      openBrowser: (url) async {
        Timer(const Duration(milliseconds: 20), () => l.cancel());
        return true;
      },
    );
    await expectLater(l.run(), throwsA(isA<RemoteException>()));
  });
}
