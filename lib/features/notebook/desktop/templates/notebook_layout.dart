import 'package:material_ui/material_ui.dart';

import '../../../../shared/ui/organisms/glass_background.dart';

/// El armado del cuaderno: fondo de cristal, barra arriba, columna izquierda, pestañas de sección sobre la hoja, panel
/// de herramientas a la derecha y barra de estado. Lo que es null no ocupa lugar; [bare] quita los márgenes.
class NotebookLayout extends StatelessWidget {
  const NotebookLayout({
    super.key,
    required this.sections,
    required this.editor,
    this.top,
    this.banner,
    this.left,
    this.right,
    this.status,
    this.bare = false,
  });
  final Widget sections, editor;
  final Widget? top, banner, left, right, status;
  final bool bare;

  /// Ancho de la columna y del panel según el ancho de la ventana.
  static (double, double) widths(double window) => window < 1100 ? (180, 240) : (212, 272);

  @override
  Widget build(BuildContext context) {
    const gap = SizedBox(width: 12, height: 12);
    return GlassBackground(
      child: Padding(
        padding: EdgeInsets.all(bare ? 0 : 12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            if (top != null) ...[top!, gap],
            ?banner,
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  if (left != null) ...[left!, gap],
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        sections,
                        const SizedBox(height: 8),
                        Expanded(child: editor),
                      ],
                    ),
                  ),
                  if (right != null) ...[gap, right!],
                ],
              ),
            ),
            if (status != null) ...[gap, status!],
          ],
        ),
      ),
    );
  }
}
