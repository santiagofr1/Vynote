import 'package:window_manager/window_manager.dart';

// Ventana de escritorio (Linux, Windows, macOS): pantalla completa real. Sin la librería nativa (tests, tablet) no hace nada.

/// Pone o saca la ventana de pantalla completa. Si no se puede (sin ventana, sin librería), no pasa nada.
Future<void> setDesktopFullScreen(bool on) async {
  try {
    WindowManager.instance.getCurrent()?.isFullScreen = on;
  } catch (_) {
    // sin librería nativa (flutter test) o sin ventana: se ignora
  }
}

/// ¿La ventana está en pantalla completa? false si no se puede saber.
Future<bool> isDesktopFullScreen() async {
  try {
    return WindowManager.instance.getCurrent()?.isFullScreen ?? false;
  } catch (_) {
    return false;
  }
}
