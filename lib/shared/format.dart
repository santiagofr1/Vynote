// Textos de fechas y nombres que se muestran en pantalla (dependen del idioma).

import 'package:intl/intl.dart';

import '../l10n/app_localizations.dart';

/// 'hoy 14:05', 'ayer 09:30', '03/11' o '03/11/2024' si es de otro año. Vacío si nunca se editó.
String fmtDate(L l, int ms, {DateTime? now}) {
  if (ms == 0) return '';
  final d = DateTime.fromMillisecondsSinceEpoch(ms);
  now ??= DateTime.now();
  final hm = DateFormat(l.datePatternTime, l.localeName).format(d);
  if (d.year == now.year && d.month == now.month && d.day == now.day) return l.dateToday(hm);
  final y = now.subtract(const Duration(days: 1));
  if (d.year == y.year && d.month == y.month && d.day == y.day) return l.dateYesterday(hm);
  return DateFormat(d.year != now.year ? l.datePatternDayMonthYear : l.datePatternDayMonth, l.localeName).format(d);
}

/// Nombre de un cuaderno creado sin escribir uno: "Mi cuaderno 04/12/2026 15:30" (fecha y hora con el formato del idioma).
String autoNotebookName(L l, {DateTime? now}) => l.newNotebookAutoName(
  DateFormat('${l.datePatternDayMonthYear} ${l.datePatternTime}', l.localeName).format(now ?? DateTime.now()),
);
