part of '../notebook_doc.dart';

/// Lo que hay en una hoja, con coordenadas LOCALES (y = 0 es el borde de arriba de esa hoja).
/// Es lo que se guarda en cada archivo `.sheet`.
class SheetContent {
  final List<Stroke> strokes;
  final List<TextBlock> texts;
  final List<Item> items;
  SheetContent({List<Stroke>? strokes, List<TextBlock>? texts, List<Item>? items})
    : strokes = strokes ?? [],
      texts = texts ?? [],
      items = items ?? [];

  bool get isEmpty => strokes.isEmpty && texts.isEmpty && items.isEmpty;

  /// Copia independiente (mismos ids, mismas coordenadas locales).
  SheetContent copy() => SheetContent(
    strokes: [for (final s in strokes) s.moved(Offset.zero)],
    texts: [for (final t in texts) t.copy()],
    items: [for (final i in items) i.copy()],
  );
}

/// Mapa de elementos que avisa cada vez que se agrega, reemplaza o saca uno (para saber qué hoja cambió).
class _TrackedMap<V extends Layered> extends MapBase<String, V> {
  final Map<String, V> inner;
  final void Function(V) _touch;
  _TrackedMap(this.inner, this._touch);

  @override
  V? operator [](Object? key) => inner[key];
  @override
  void operator []=(String key, V value) {
    final old = inner[key];
    if (old != null) _touch(old); // la hoja donde estaba
    inner[key] = value;
    _touch(value); // y la hoja donde queda
  }

  @override
  V? remove(Object? key) {
    final old = inner.remove(key);
    if (old != null) _touch(old);
    return old;
  }

  @override
  void clear() {
    inner.values.forEach(_touch);
    inner.clear();
  }

  @override
  Iterable<String> get keys => inner.keys;
  @override
  Iterable<V> get values => inner.values;
  @override
  Iterable<MapEntry<String, V>> get entries => inner.entries;
  @override
  int get length => inner.length;
  @override
  bool get isEmpty => inner.isEmpty;
  @override
  bool get isNotEmpty => inner.isNotEmpty;
  @override
  bool containsKey(Object? key) => inner.containsKey(key);
  @override
  void forEach(void Function(String, V) action) => inner.forEach(action);
}
