// Textos de duraciones y títulos que no dependen del idioma.

String _pad2(int n) => n.toString().padLeft(2, '0');

/// Título por defecto de una página nueva: 'dd/mm' de hoy.
String todayTitle({DateTime? now}) {
  final d = now ?? DateTime.now();
  return '${_pad2(d.day)}/${_pad2(d.month)}';
}

/// Duración en ms → 'm:ss'.
String fmtDuration(int ms) => '${ms ~/ 60000}:${_pad2((ms ~/ 1000) % 60)}';
