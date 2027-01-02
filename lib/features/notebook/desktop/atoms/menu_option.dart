import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/glass_style.dart';

/// Opción de un menú de formato (tamaño, fuente).
class MenuOption extends StatelessWidget {
  const MenuOption({super.key, required this.label, required this.selected, required this.onTap, this.style, this.icon});
  final String label;
  final bool selected;
  final VoidCallback onTap;
  final TextStyle? style;
  final IconData? icon;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    final radius = BorderRadius.circular(kGlassControlRadius);
    return InkWell(
      canRequestFocus: false,
      borderRadius: radius,
      onTap: onTap,
      child: Container(
        height: 32,
        width: 180,
        padding: const EdgeInsets.symmetric(horizontal: 12),
        alignment: Alignment.centerLeft,
        decoration: BoxDecoration(color: selected ? g.text.withValues(alpha: .09) : null, borderRadius: radius),
        child: Row(
          children: [
            if (icon != null) ...[Icon(icon, size: 16, color: g.muted), const SizedBox(width: 6)],
            Expanded(
              child: Text(
                label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 13, color: g.text).merge(style),
              ),
            ),
          ],
        ),
      ),
    );
  }
}
