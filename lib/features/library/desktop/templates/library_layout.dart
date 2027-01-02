import 'package:material_ui/material_ui.dart';

import '../../../../shared/ui/atoms/glass_panel.dart';
import '../../../../shared/ui/organisms/glass_background.dart';

/// El armado de la biblioteca: fondo de cristal, barra arriba y tres paneles (carpetas, centro y vista previa).
class LibraryLayout extends StatelessWidget {
  const LibraryLayout({
    super.key,
    required this.top,
    required this.side,
    required this.title,
    required this.center,
    required this.preview,
  });
  final Widget top, title, center;

  /// Reciben el ancho que les toca (más angosto en ventanas chicas).
  final Widget Function(double width) side, preview;

  @override
  Widget build(BuildContext context) {
    final narrow = MediaQuery.sizeOf(context).width < 1000;
    return GlassBackground(
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            top,
            const SizedBox(height: 12),
            Expanded(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  side(narrow ? 190 : 224),
                  const SizedBox(width: 12),
                  Expanded(
                    child: GlassPanel(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: [
                          title,
                          Expanded(child: center),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 12),
                  preview(narrow ? 220 : 250),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}
