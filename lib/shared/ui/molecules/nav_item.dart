import 'package:material_ui/material_ui.dart';

import '../../../core/theme/glass_style.dart';

/// Un renglón de la navegación lateral: ícono y nombre.
class NavItem extends StatelessWidget {
  const NavItem({super.key, required this.icon, required this.label, required this.selected, required this.onTap});

  final IconData icon;
  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    return Semantics(
      selected: selected,
      button: true,
      child: Material(
        color: selected ? g.selected : Colors.transparent,
        borderRadius: BorderRadius.circular(kGlassControlRadius),
        child: InkWell(
          borderRadius: BorderRadius.circular(kGlassControlRadius),
          onTap: onTap,
          child: Container(
            height: 36,
            padding: const EdgeInsets.symmetric(horizontal: 12),
            child: Row(
              children: [
                Icon(icon, size: 18, weight: 300, color: g.text),
                const SizedBox(width: 11),
                Expanded(
                  child: Text(
                    label,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(color: g.text, fontWeight: selected ? FontWeight.w500 : FontWeight.w400),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
