import 'package:flutter/widgets.dart';

import '../core/domain/domain.dart';

/// Lee a mano alzada (trazos -> texto). Solo hay en Android; en el resto, quien llama pide escribir el nombre.
abstract class HandwritingRecognizer {
  /// La etiqueta del modelo que se usa (por ejemplo `es-AR`; ver [inkModelTag]). Al cambiarla, lo que se lea desde
  /// entonces usa el modelo nuevo (se baja la próxima vez que haga falta).
  String get tag;
  set tag(String value);

  /// Borra los modelos de es / en / pt bajados que no sean [keepTag].
  Future<void> deleteUnusedModels(String keepTag);

  /// Si el modelo del idioma ya está bajado (la primera vez hay que bajarlo).
  Future<bool> isModelReady();

  /// Se asegura de tener el modelo (lo baja si falta). De vuelo único: si ya hay una bajada en curso, espera esa misma.
  /// Devuelve false si no se pudo.
  Future<bool> ensureModel();

  /// El texto que se leyó de [strokes], o null si no se pudo (baja el modelo si falta).
  Future<String?> recognize(List<Stroke> strokes);
}

/// Ejecuta [run] de a una: mientras haya una corriendo, quien llame de nuevo recibe la misma. Al terminar (bien o mal)
/// se libera y la próxima llamada arranca de cero (así un fallo se puede reintentar).
class SingleFlight<T> {
  Future<T>? _current;

  /// Hay una en curso.
  bool get running => _current != null;

  Future<T> run(Future<T> Function() task) {
    final cur = _current;
    if (cur != null) return cur;
    late final Future<T> f;
    f = task().whenComplete(() {
      if (identical(_current, f)) _current = null;
    });
    _current = f;
    return f;
  }
}

/// Pone el reconocedor de letra a mano (null donde no hay) a la vista de toda la app.
class HandwritingScope extends InheritedWidget {
  const HandwritingScope({super.key, required this.recognizer, required super.child});
  final HandwritingRecognizer? recognizer;

  /// El reconocedor vigente; null si la plataforma no tiene.
  static HandwritingRecognizer? of(BuildContext c) =>
      c.dependOnInheritedWidgetOfExactType<HandwritingScope>()?.recognizer;

  @override
  bool updateShouldNotify(HandwritingScope old) => !identical(recognizer, old.recognizer);
}
