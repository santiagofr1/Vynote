part of '../sheet_image_cache.dart';

/// Una franja ya generada: [fullW] x [fullH] es el tamaño de la hoja entera para la que se hizo.
class InkStrip {
  final ui.Image image;
  final int fullW, fullH;
  InkStrip(this.image, this.fullW, this.fullH);
  int get bytes => image.width * image.height * 4;
}

/// Imágenes de una tanda de tinta de una hoja. Es un [Listenable]: avisa cuando hay algo nuevo para dibujar.
class InkImage extends ChangeNotifier {
  final SheetImageCache _cache;
  final String key, sheetId;
  List<InkStrip?> strips = [];

  /// Trazos con los que se generaron las franjas (solo valen mientras la tanda tenga esos mismos).
  List<Stroke>? imageStrokes;

  /// Tamaño en píxeles que haría falta ahora.
  int wantW = 0, wantH = 0;

  /// Graba las filas [y0, y1) de la tanda (con los trazos de la última pintura) a [w] x [h] píxeles; null si ahora no
  /// se puede (trazos ocultos).
  ui.Picture? Function(int w, int h, int y0, int y1)? record;

  /// Franjas de esta tanda (las fija el pintor según los puntos).
  int stripN = 4;
  List<Stroke>? recStrokes;

  /// No entró en el presupuesto de memoria (o falló): queda vectorial hasta que cambie algo.
  bool refused = false;

  /// Había trazos ocultos al grabar: no se genera hasta la próxima pintura.
  bool blocked = false;

  /// Lo desalojó otra tanda: no se regenera solo por quietud mientras su hoja esté fuera de la ventana (si no, las
  /// hojas de afuera se desalojarían una a otra sin parar).
  bool evicted = false;
  int stamp = 0;

  /// Cómo se dibujó la última vez y si valía una imagen (para el benchmark).
  InkPaintMode mode = InkPaintMode.small;
  bool cacheable = false;
  Timer? _timer;
  bool _gone = false;
  int _gen = 0;

  InkImage._(this._cache, this.key, this.sheetId);

  String stripKey(int i) => '$key#$i';
  Iterable<String> get readyStripKeys => [
    for (var i = 0; i < strips.length; i++)
      if (strips[i] != null) stripKey(i),
  ];
  bool get hasImage => strips.any((s) => s != null);
  int get bytes => strips.fold(0, (a, s) => a + (s?.bytes ?? 0));

  /// Cambió la cantidad de franjas de la tanda: lo generado no encaja.
  void ensureStrips() {
    if (strips.length == stripN) return;
    for (final s in strips) {
      s?.image.dispose();
    }
    strips = List.filled(stripN, null);
    _gen++;
  }

  bool stripCurrent(int i) {
    ensureStrips();
    final s = strips[i];
    return s != null && s.fullW == wantW && s.fullH == wantH;
  }

  bool get stripCurrentAll {
    ensureStrips();
    for (var i = 0; i < strips.length; i++) {
      if (!stripCurrent(i)) return false;
    }
    return true;
  }

  /// Falta alguna franja, o alguna es de otro tamaño (zoom).
  bool get needsImage => !stripCurrentAll;

  /// Cambió el tamaño pedido (zoom): se espera a que quede quieto para regenerar.
  void want(int w, int h) {
    if (w == wantW && h == wantH) return;
    wantW = w;
    wantH = h;
    _cancelTimer();
    refused = false;
  }

  /// Programa la generación (a los [SheetImageCache.quiet] ms) si hace falta y todavía no está programada.
  void schedule() {
    if (_gone || _cache._disposed || _timer != null || _cache._ready.contains(this) || refused || !needsImage) return;
    if (evicted && !_cache.protectedSheets.contains(sheetId)) return;
    _timer = Timer(_cache.quiet, () {
      _timer = null;
      if (_gone || _cache._disposed) return;
      _cache._ready.add(this);
      _cache._kick();
    });
  }

  void _cancelTimer() {
    _timer?.cancel();
    _timer = null;
  }

  /// Suelta todo y cancela lo pendiente. No avisa: se llama también al pintar.
  void invalidate() {
    _gen++;
    _cancelTimer();
    _cache._ready.remove(this);
    for (var i = 0; i < strips.length; i++) {
      strips[i]?.image.dispose();
      strips[i] = null;
    }
    imageStrokes = null;
    refused = false;
    evicted = false;
    blocked = false;
  }

  /// Desalojo por falta de lugar: suelta las franjas y avisa (el pintor deja de usarlas).
  void evict({bool notify = true}) {
    _gen++;
    for (var i = 0; i < strips.length; i++) {
      strips[i]?.image.dispose();
      strips[i] = null;
    }
    imageStrokes = null;
    refused = false;
    evicted = true;
    if (notify) notifyListeners();
  }

  void _dispose() {
    _gone = true;
    invalidate();
    record = null;
    recStrokes = null;
    dispose();
  }

  @override
  void notifyListeners() {
    if (!_gone) super.notifyListeners();
  }

  static bool sameStrokes(List<Stroke>? a, List<Stroke> b) {
    if (a == null) return false;
    if (identical(a, b)) return true;
    if (a.length != b.length) return false;
    for (var i = 0; i < a.length; i++) {
      if (!identical(a[i], b[i])) return false;
    }
    return true;
  }
}
