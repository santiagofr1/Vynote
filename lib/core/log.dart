import 'package:flutter/foundation.dart';

/// Registro mínimo de la app: una línea por aviso con el prefijo `[Vynote/<área>]`.
///
/// Sale por la consola (logcat en Android) y sin timers (`debugPrintSynchronously`), así que se puede usar desde
/// cualquier isolate y en los tests sin dejar nada pendiente. Sirve para lo que NO es normal pero no tumba nada:
/// un error que se traga y se sigue. Los errores esperados (un archivo que falta, un JSON roto que se rearma solo)
/// no se registran: llevan un comentario que explica por qué se ignoran.
abstract final class Log {
  /// Información de seguimiento.
  static void i(String area, String message) => _out('I', area, message);

  /// Algo salió mal pero la app sigue como si nada (se reintenta, se usa un valor de respaldo, etc.).
  static void w(String area, String message, [Object? error, StackTrace? stack]) =>
      _out('W', area, message, error, stack);

  /// Un error que no debería pasar.
  static void e(String area, String message, [Object? error, StackTrace? stack]) =>
      _out('E', area, message, error, stack);

  static void _out(String level, String area, String message, [Object? error, StackTrace? stack]) {
    final b = StringBuffer('[Vynote/$area] $level $message');
    if (error != null) b.write(': $error');
    if (stack != null) b.write('\n$stack');
    debugPrintSynchronously(b.toString(), wrapWidth: null);
  }
}
