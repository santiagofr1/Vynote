import 'dart:async';

import 'package:material_ui/material_ui.dart';

import '../../l10n/l10n.dart';

/// Corre [work] y, si tarda más de 400 ms (elegir el archivo también cuenta), muestra un diálogo con [title] y una
/// barra; si termina antes, ni se ve. [work] avisa la página que va por el notificador (0 = todavía eligiendo el
/// archivo: "Elegí el archivo…"; si no, [label] o "Hoja n"). El diálogo se cierra solo al terminar, con o sin error.
Future<T> withDelayedProgress<T>(
  BuildContext context,
  String title,
  Future<T> Function(ValueNotifier<int> progress) work, {
  String Function(int n)? label,
}) async {
  final progress = ValueNotifier(0);
  var shown = false;
  final nav = Navigator.of(context);
  final timer = Timer(const Duration(milliseconds: 400), () {
    if (!context.mounted) return;
    shown = true;
    unawaited(
      showDialog(
        context: context,
        barrierDismissible: false,
        builder: (ctx) => AlertDialog(
          title: Text(title),
          content: SizedBox(
            width: 320, // ancho fijo: el texto cambia de "Elegí el archivo" a "Hoja n" sin mover el diálogo
            child: ValueListenableBuilder(
              valueListenable: progress,
              builder: (_, n, _) => Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const LinearProgressIndicator(),
                  const SizedBox(height: 12),
                  Text(n == 0 ? ctx.l10n.notebookPickFile : (label ?? ctx.l10n.sheetLabel)(n), maxLines: 1),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  });
  try {
    return await work(progress);
  } finally {
    timer.cancel();
    if (shown && nav.canPop()) nav.pop();
  }
}
