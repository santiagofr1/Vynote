import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/glass_style.dart';

/// Una acción de la vista previa: ícono, nombre y su tecla.
class PreviewAction extends StatelessWidget {
  const PreviewAction({
    super.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.shortcut,
    this.danger = false,
    this.filled = false,
  });
  final IconData icon;
  final String label;
  final String? shortcut;
  final VoidCallback onTap;
  final bool danger, filled;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    final color = danger ? Theme.of(context).colorScheme.error : g.text;
    return InkWell(
      borderRadius: BorderRadius.circular(kGlassControlRadius),
      onTap: onTap,
      child: Container(
        height: 32,
        padding: const EdgeInsets.symmetric(horizontal: 10),
        child: Row(
          children: [
            Icon(icon, size: 16, weight: 300, fill: filled ? 1 : 0, color: color),
            const SizedBox(width: 11),
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: color),
              ),
            ),
            if (shortcut != null) Text(shortcut!, style: TextStyle(fontSize: 11, color: g.muted)),
          ],
        ),
      ),
    );
  }
}
