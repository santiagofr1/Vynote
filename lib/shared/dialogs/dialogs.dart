import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/domain.dart';
import '../../core/theme/glass_style.dart';
import '../../l10n/l10n.dart';
import '../format.dart';

// Diálogos compartidos entre la biblioteca y el cuaderno.

/// Hoja inferior que nunca desborda: ocupa lo que necesita, scrollea si no entra (pantalla baja,
/// horizontal) y sube con el teclado.
Future<T?> showSafeSheet<T>(BuildContext context, Widget Function(BuildContext) builder) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (ctx) => SingleChildScrollView(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(ctx).bottom),
    child: SafeArea(top: false, child: builder(ctx)),
  ),
);

Future<String?> askText(BuildContext context, String title, {String initial = '', String hint = '', String? ok}) {
  final c = TextEditingController(text: initial)
    ..selection = TextSelection(baseOffset: 0, extentOffset: initial.length);
  return showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      scrollable: true,
      title: Text(title),
      content: SizedBox(
        width: 360,
        child: TextField(
          key: const Key('askText'),
          controller: c,
          autofocus: true,
          textCapitalization: TextCapitalization.sentences,
          decoration: InputDecoration(hintText: hint),
          onSubmitted: (v) => Navigator.pop(ctx, v),
        ),
      ),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.l10n.commonCancel)),
        FilledButton(
          key: const Key('askOk'),
          onPressed: () => Navigator.pop(ctx, c.text),
          child: Text(ok ?? ctx.l10n.commonDone),
        ),
      ],
    ),
  );
}

/// Como [askText], pero devuelve el texto sin espacios de los costados y null si se canceló o quedó vacío (los nombres
/// de cuadernos, carpetas y secciones nunca pueden quedar vacíos).
Future<String?> askName(BuildContext context, String title, {String initial = '', String hint = '', String? ok}) async {
  final n = (await askText(context, title, initial: initial, hint: hint, ok: ok))?.trim();
  return n == null || n.isEmpty ? null : n;
}

/// Nombre y tipo de un cuaderno nuevo: hojas (por defecto) o lienzo infinito. null si se cancela.
Future<({String name, bool canvas})?> askNewNotebook(BuildContext context, {String? hint}) {
  final c = TextEditingController();
  var canvas = false;
  String? autoName;
  return showDialog<({String name, bool canvas})>(
    context: context,
    builder: (ctx) => StatefulBuilder(
      builder: (ctx, set) {
        // el nombre automático se calcula una vez al abrir: es el que recibe si no se escribe nada
        autoName ??= autoNotebookName(ctx.l10n);
        final cs = Theme.of(ctx).colorScheme;
        Widget kind(Key key, IconData icon, String title, String sub, bool value) => Expanded(
          child: InkWell(
            key: key,
            borderRadius: BorderRadius.circular(desktopRadius(14)),
            onTap: () => set(() => canvas = value),
            child: Container(
              // el borde elegido es más grueso: el relleno lo compensa y la tarjeta no cambia de tamaño
              padding: EdgeInsets.all(canvas == value ? 12 : 13.5),
              decoration: BoxDecoration(
                borderRadius: BorderRadius.circular(desktopRadius(14)),
                border: Border.all(
                  color: canvas == value ? cs.primary : cs.outlineVariant,
                  width: canvas == value ? 2.5 : 1,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(icon, weight: 300, color: canvas == value ? cs.primary : cs.onSurfaceVariant),
                  const SizedBox(height: 6),
                  Text(title, style: const TextStyle(fontWeight: FontWeight.w500)),
                  if (sub.isNotEmpty) Text(sub, style: TextStyle(fontSize: 12.5, color: cs.onSurfaceVariant)),
                ],
              ),
            ),
          ),
        );
        return AlertDialog(
          scrollable: true,
          title: Text(ctx.l10n.newNotebookTitle),
          content: SizedBox(
            width: 420,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                TextField(
                  key: const Key('askText'),
                  controller: c,
                  autofocus: true,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(hintText: hint ?? autoName),
                  onSubmitted: (v) => Navigator.pop(ctx, (name: v, canvas: canvas)),
                ),
                const SizedBox(height: 16),
                // las dos tarjetas miden lo mismo (la del lienzo, que lleva el texto de ayuda)
                IntrinsicHeight(
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      kind(const Key('nbKindSheets'), Symbols.description, ctx.l10n.newNotebookSheets, '', false),
                      const SizedBox(width: 10),
                      kind(
                        const Key('nbKindCanvas'),
                        Symbols.gesture,
                        ctx.l10n.newNotebookCanvas,
                        ctx.l10n.newNotebookCanvasHint,
                        true,
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.l10n.commonCancel)),
            FilledButton(
              key: const Key('askOk'),
              onPressed: () => Navigator.pop(ctx, (name: c.text, canvas: canvas)),
              child: Text(ctx.l10n.commonCreate),
            ),
          ],
        );
      },
    ),
  );
}

/// Pregunta sí o no con un diálogo común: [title], [body] opcional, un botón para cancelar ([cancel], por defecto
/// "Cancelar") y el botón que confirma ([ok], con la key [okKey]). false si se cancela o se cierra.
Future<bool> confirmAction(
  BuildContext context, {
  required String title,
  String? body,
  required String ok,
  required Key okKey,
  String? cancel,
}) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(title),
        content: body == null ? null : Text(body),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(cancel ?? ctx.l10n.commonCancel)),
          FilledButton(key: okKey, onPressed: () => Navigator.pop(ctx, true), child: Text(ok)),
        ],
      ),
    ) ??
    false;

Future<bool> confirmDelete(BuildContext context, String title, String msg) async =>
    await showDialog<bool>(
      context: context,
      builder: (ctx) {
        final cs = Theme.of(ctx).colorScheme;
        return AlertDialog(
          scrollable: true,
          icon: Icon(Symbols.delete, color: cs.error, weight: 300),
          title: Text(title),
          content: Text(msg, style: TextStyle(color: cs.onSurfaceVariant)),
          actions: [
            TextButton(onPressed: () => Navigator.pop(ctx, false), child: Text(ctx.l10n.commonCancel)),
            FilledButton(
              key: const Key('confirmDelete'),
              style: FilledButton.styleFrom(backgroundColor: cs.error, foregroundColor: cs.onError),
              onPressed: () => Navigator.pop(ctx, true),
              child: Text(ctx.l10n.commonDelete),
            ),
          ],
        );
      },
    ) ??
    false;

Future<bool> confirmDeleteNotebook(BuildContext context, Notebook nb) =>
    confirmDelete(context, context.l10n.deleteNotebookTitle(nb.name), context.l10n.deleteNotebookBody(nb.totalSheets));

Future<String?> askPin(BuildContext context, String title, {String? subtitle}) {
  final c = TextEditingController();
  return showDialog<String>(
    context: context,
    builder: (ctx) {
      final cs = Theme.of(ctx).colorScheme;
      return AlertDialog(
        icon: Icon(Symbols.lock, weight: 300, color: cs.primary),
        title: Text(title),
        content: SizedBox(
          width: 300,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              if (subtitle != null)
                Padding(
                  padding: const EdgeInsets.only(bottom: 12),
                  child: Text(subtitle, style: TextStyle(color: cs.onSurfaceVariant)),
                ),
              TextField(
                key: const Key('pinField'),
                controller: c,
                autofocus: true,
                obscureText: true,
                keyboardType: TextInputType.number,
                textAlign: TextAlign.center,
                style: const TextStyle(fontSize: 24, letterSpacing: 8),
                decoration: InputDecoration(hintText: ctx.l10n.pinHint),
                onSubmitted: (v) => Navigator.pop(ctx, v),
              ),
            ],
          ),
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx), child: Text(ctx.l10n.commonCancel)),
          FilledButton(
            key: const Key('pinOk'),
            onPressed: () => Navigator.pop(ctx, c.text),
            child: Text(ctx.l10n.commonDone),
          ),
        ],
      );
    },
  );
}

/// Aviso abajo; reemplaza al anterior para que no se encolen.
void snack(
  BuildContext context,
  String m, {
  Duration duration = const Duration(seconds: 4),
  double width = 340,
  SnackBarAction? action,
}) => ScaffoldMessenger.of(context)
  ..hideCurrentSnackBar()
  ..showSnackBar(SnackBar(content: Text(m), duration: duration, width: width, action: action));
