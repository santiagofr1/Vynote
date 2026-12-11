import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/auth_io.dart' as auth;
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../core/log.dart';
import 'drive_remote_store.dart';
import 'google_config.dart';
import 'google_loopback.dart';
import 'remote_store.dart';
import 'secret_service.dart';
import 'sync_backend.dart';

/// Con `drive.file` la app solo ve lo que ella misma crea (la carpeta `Vynote` y su contenido).
const kDriveScope = 'https://www.googleapis.com/auth/drive.file';

/// Dónde se guardan los tokens. La implementación real usa el almacenamiento seguro del sistema (Keystore en Android,
/// libsecret en Linux, Credential Manager en Windows).
abstract class TokenStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
  Future<void> delete(String key);
}

class SecureTokenStore implements TokenStore {
  const SecureTokenStore();
  // resetOnError: false (#70): por defecto el plugin borra TODO el almacén ante cualquier error al descifrar
  // (Keystore caído tras una actualización, backup restaurado sin claves) y se perdían la cuenta y la clave E2E.
  static final _s = FlutterSecureStorage(aOptions: AndroidOptions(resetOnError: false));
  // Sin llavero en Linux (ver SecretService) no se toca el plugin: leer da null, borrar no hace nada y guardar
  // avisa con un error que la pantalla muestra.
  @override
  Future<String?> read(String key) async => await SecretService.available() ? _s.read(key: key) : null;
  @override
  Future<void> write(String key, String value) async {
    if (!await SecretService.available()) throw const RemoteException(kNoSecretServiceMessage);
    await _s.write(key: key, value: value);
  }

  @override
  Future<void> delete(String key) async {
    if (await SecretService.available()) await _s.delete(key: key);
  }
}

/// Envuelve otro almacén para que un fallo del Keystore no tire la app ni borre nada (#70): leer con error da null,
/// escribir con error borra la clave rota y reintenta una vez.
class TolerantTokenStore implements TokenStore {
  const TolerantTokenStore([this.inner = const SecureTokenStore()]);
  final TokenStore inner;

  @override
  Future<String?> read(String key) async {
    try {
      return await inner.read(key);
    } catch (e, st) {
      Log.w('auth', 'no se pudo leer $key del almacén seguro (se toma como vacío)', e, st);
      return null;
    }
  }

  @override
  Future<void> write(String key, String value) async {
    try {
      await inner.write(key, value);
    } on RemoteException {
      rethrow;
    } catch (e, st) {
      Log.w('auth', 'no se pudo guardar $key en el almacén seguro (se borra y se reintenta)', e, st);
      try {
        await inner.delete(key);
      } catch (_) {}
      await inner.write(key, value);
    }
  }

  @override
  Future<void> delete(String key) async {
    try {
      await inner.delete(key);
    } catch (e, st) {
      Log.w('auth', 'no se pudo borrar $key del almacén seguro', e, st);
    }
  }
}

/// Login con Google, con un solo camino para Android, Linux y Windows: `googleapis_auth`, flujo de app instalada
/// (navegador + servidor local en 127.0.0.1 + PKCE), permiso `drive.file`. El refresh token se guarda en el
/// almacenamiento seguro y el token de acceso se renueva solo; por eso sirve también para la tarea de fondo de Android.
/// En Android, el canje espera a que la app vuelva a primer plano (si no, el sistema le corta la red).
/// En otras plataformas [configured] es false.
class GoogleBackend implements SyncBackend {
  GoogleBackend([this._tokens = const TolerantTokenStore(), Future<void> Function(String token)? revoker])
    : _revoker = revoker ?? _revoke;
  final TokenStore _tokens;
  final Future<void> Function(String token) _revoker;

  static const _kDesktopKey = 'opennote.google.desktop.credentials';
  static const _kDesktopMail = 'opennote.google.desktop.account';

  // Claves de la sesión vieja de Android (versiones con google_sign_in); solo se usan para limpiarlas.
  static const _kLegacyRefresh = 'opennote.google.android.refresh';
  static const _kLegacyAccount = 'opennote.google.android.account';

  @override
  bool get configured => GoogleConfig.ready;

  @override
  String get missingConfig => GoogleConfig.missing;

  @override
  Future<SyncSession?> restore() async {
    if (!configured) return null;
    final s = await _restoreStored();
    if (s == null) unawaited(_clearLegacyAndroid());
    return s;
  }

  @override
  Future<SyncSession?> restoreInBackground() async {
    if (!configured) return null;
    return _restoreStored();
  }

  @override
  Future<SyncSession> signIn() async {
    if (!configured) throw const RemoteException('Falta configurar el proyecto de Google');
    return _signInBrowser();
  }

  @override
  Future<void> signOut({bool revoke = false}) async {
    // Sin [revoke] solo se olvida la sesión en este dispositivo: revocar en Google quita el permiso de la app en toda la
    // cuenta y rompería la sesión de los otros dispositivos (comparten el client id). Con [revoke] es de mejor esfuerzo:
    // sin red igual se borra.
    if (revoke) {
      try {
        final raw = await _tokens.read(_kDesktopKey);
        final refresh = raw == null ? null : (jsonDecode(raw) as Map)['refreshToken'] as String?;
        if (refresh != null) await _revoker(refresh);
      } catch (e, st) {
        Log.w('auth', 'no se pudo revocar el acceso en Google (se borra igual de este dispositivo)', e, st);
      }
    }
    await _tokens.delete(_kDesktopKey);
    await _tokens.delete(_kDesktopMail);
    await _clearLegacyAndroid();
  }

  /// Usuarios que se conectaron con la versión anterior de Android: se revoca su refresh token viejo y se borran sus
  /// claves. De mejor esfuerzo: cualquier error se ignora.
  Future<void> _clearLegacyAndroid() async {
    if (!Platform.isAndroid) return;
    try {
      final old = await _tokens.read(_kLegacyRefresh);
      if (old != null) {
        await _revoke(old);
        await _tokens.delete(_kLegacyRefresh);
      }
      await _tokens.delete(_kLegacyAccount);
    } catch (e, st) {
      Log.w('auth', 'no se pudo limpiar la sesión vieja de Android', e, st);
    }
  }

  static Future<void> _revoke(String token) async {
    try {
      await http
          .post(Uri.parse('https://oauth2.googleapis.com/revoke'), body: {'token': token})
          .timeout(const Duration(seconds: 10));
    } catch (e, st) {
      Log.w('auth', 'no se pudo revocar el token', e, st);
    }
  }

  // ------------------------------------------------------------------ Todas las plataformas

  auth.ClientId get _desktopId => auth.ClientId(GoogleConfig.desktopClientId, GoogleConfig.desktopClientSecret);

  Future<SyncSession?> _restoreStored() async {
    final raw = await _tokens.read(_kDesktopKey);
    if (raw == null) {
      Log.i('auth', 'no hay sesión de Google guardada');
      return null;
    }
    final j = jsonDecode(raw) as Map;
    final creds = auth.AccessCredentials(
      // vencido a propósito: en el primer pedido se renueva con el refresh token
      auth.AccessToken('Bearer', '', DateTime.utc(1970)),
      j['refreshToken'] as String,
      [kDriveScope],
    );
    final client = auth.autoRefreshingClient(_desktopId, creds, http.Client());
    final mail = await _tokens.read(_kDesktopMail) ?? 'cuenta de Google';
    return SyncSession(mail, DriveRemoteStore(client));
  }

  LoopbackLogin? _login;

  /// Corta un login en curso (cierra el servidor local y libera la pantalla).
  void cancelSignIn() => _login?.cancel();

  Future<SyncSession> _signInBrowser() async {
    final android = Platform.isAndroid;
    String? pkg;
    if (android) {
      try {
        pkg = (await PackageInfo.fromPlatform()).packageName;
      } catch (_) {
        pkg = 'io.github.santiagofr1.vynote';
      }
    }
    final lifecycle = android ? AppLifecycleStream() : null;
    final http.Client exchangeClient = http.Client();
    final login = _login = LoopbackLogin(
      clientId: GoogleConfig.desktopClientId,
      scopes: [kDriveScope],
      androidPackage: pkg,
      requireForeground: android,
      lifecycleChanges: lifecycle?.stream,
      // abre el navegador; Google vuelve a http://127.0.0.1:<puerto> y el canje espera a que la app esté al frente
      openBrowser: (url) => launchUrl(url, mode: LaunchMode.externalApplication),
      exchange: (code, redirect, verifier) => auth.obtainAccessCredentialsViaCodeExchange(
        exchangeClient,
        _desktopId,
        code,
        redirectUrl: redirect,
        codeVerifier: verifier,
      ),
    );
    final auth.AccessCredentials creds;
    try {
      creds = await login.run();
    } finally {
      _login = null;
      lifecycle?.dispose();
      exchangeClient.close();
    }
    final client = auth.autoRefreshingClient(_desktopId, creds, http.Client());
    final refresh = client.credentials.refreshToken;
    if (refresh == null) {
      client.close();
      throw const RemoteException('Google no devolvió un token de renovación. Probá de nuevo.');
    }
    await _tokens.write(_kDesktopKey, jsonEncode({'refreshToken': refresh}));
    final mail = await _emailOf(client);
    await _tokens.write(_kDesktopMail, mail);
    return SyncSession(mail, DriveRemoteStore(client));
  }

  Future<String> _emailOf(http.Client client) async {
    try {
      final about = await drive.DriveApi(client).about.get($fields: 'user(emailAddress)');
      return about.user?.emailAddress ?? 'cuenta de Google';
    } catch (_) {
      // sin el mail se muestra un nombre genérico
      return 'cuenta de Google';
    }
  }
}
