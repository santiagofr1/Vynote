import 'dart:io';

/// Datos del cliente de Google. Se pasan al compilar con `--dart-define-from-file=assets/config/google_oauth.json` (el del repo; el
/// release los toma de secretos del repositorio).
///
/// Si faltan, la app compila y anda igual: la pantalla de sincronización avisa que falta configurar.
class GoogleConfig {
  /// Android, Linux y Windows: cliente OAuth de tipo "Aplicación de escritorio" (se usa también en Android, con el
  /// navegador). Google exige mandar el secreto en el canje del código aunque en una app instalada no sea secreto de
  /// verdad.
  static const desktopClientId = String.fromEnvironment('GOOGLE_DESKTOP_CLIENT_ID');
  static const desktopClientSecret = String.fromEnvironment('GOOGLE_DESKTOP_CLIENT_SECRET');

  static bool get desktopReady => desktopClientId.isNotEmpty && desktopClientSecret.isNotEmpty;

  static bool get isDesktop => Platform.isLinux || Platform.isWindows || Platform.isMacOS;

  /// ¿Está lo necesario para esta plataforma?
  static bool get ready => (Platform.isAndroid || isDesktop) && desktopReady;

  /// Qué falta, en castellano.
  static String get missing {
    if (Platform.isAndroid || isDesktop) {
      return [
        if (desktopClientId.isEmpty) 'GOOGLE_DESKTOP_CLIENT_ID',
        if (desktopClientSecret.isEmpty) 'GOOGLE_DESKTOP_CLIENT_SECRET',
      ].join(', ');
    }
    return 'esta plataforma no está soportada';
  }
}
