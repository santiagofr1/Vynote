// Copiado de universal_spell_check 0.1.3 (MIT, Manish Kumar Panday). Ver LICENSE en esta carpeta.
// Solo se copió SpellCheckRange (lo mínimo que usa text_checker.dart).

/// Un rango mal escrito con sus sugerencias. Offsets UTF-16, fin exclusivo.
class SpellCheckRange {
  const SpellCheckRange(this.start, this.end, this.suggestions);

  final int start;
  final int end;
  final List<String> suggestions;

  @override
  bool operator ==(Object other) =>
      other is SpellCheckRange &&
      other.start == start &&
      other.end == end &&
      other.suggestions.length == suggestions.length &&
      [for (var i = 0; i < suggestions.length; i++) suggestions[i] == other.suggestions[i]].every((e) => e);

  @override
  int get hashCode => Object.hash(start, end, Object.hashAll(suggestions));
}
