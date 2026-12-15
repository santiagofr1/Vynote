/// Días que un cuaderno se queda en la papelera antes de borrarse solo.
const kTrashDays = 15;

/// Un cuaderno en la papelera: su entrada del índice tal cual estaba (carpeta, pin, favorito...) más cuándo se borró.
class TrashEntry {
  TrashEntry({
    required this.id,
    required this.name,
    required this.deletedAt,
    required this.sheets,
    required this.entry,
  });

  final String id;
  final String name;
  final int deletedAt; // ms
  final int sheets; // cantidad de hojas al borrarlo (para mostrar)
  final Map<String, dynamic> entry; // `Notebook.toJson()` tal cual estaba en el índice

  DateTime get _expiresAt => DateTime.fromMillisecondsSinceEpoch(deletedAt).add(const Duration(days: kTrashDays));

  /// Días que le quedan (siempre al menos 1 mientras no venza).
  int daysLeft(DateTime now) {
    final ms = _expiresAt.difference(now).inMilliseconds;
    final d = (ms / Duration.millisecondsPerDay).ceil();
    return d < 1 ? 1 : d;
  }

  /// Ya pasaron [kTrashDays] días: hay que borrarlo del todo.
  bool expired(DateTime now) => !now.isBefore(_expiresAt);

  factory TrashEntry.fromJson(Map j) => TrashEntry(
    id: j['id'] as String,
    name: j['name'] as String,
    deletedAt: j['deletedAt'] as int,
    sheets: j['sheets'] is int ? j['sheets'] as int : 0,
    entry: Map<String, dynamic>.from(j['entry'] as Map),
  );

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'deletedAt': deletedAt, 'sheets': sheets, 'entry': entry};
}
