import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/glass_style.dart';

/// Texto de ayuda centrado de la columna (lista vacía).
class SideNote extends StatelessWidget {
  const SideNote(this.text, {super.key});
  final String text;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.all(18),
    child: Text(
      text,
      textAlign: TextAlign.center,
      style: TextStyle(fontSize: 12, height: 1.5, color: GlassStyle.from(context).muted),
    ),
  );
}
