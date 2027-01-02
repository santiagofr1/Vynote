import 'package:material_ui/material_ui.dart';

import '../../../core/theme/glass_style.dart';

/// Fila de una opción: título (con ayuda opcional) a la izquierda y el control a la derecha; si no entran, el control
/// baja a la línea siguiente. [divider] dibuja la raya de abajo.
class OptionRow extends StatelessWidget {
  const OptionRow({super.key, required this.title, required this.control, this.help, this.divider = true});

  final String title;
  final String? help;
  final Widget control;
  final bool divider;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.symmetric(vertical: 14),
      decoration: divider ? BoxDecoration(border: Border(bottom: BorderSide(color: g.divider))) : null,
      child: Wrap(
        alignment: WrapAlignment.spaceBetween,
        crossAxisAlignment: WrapCrossAlignment.center,
        spacing: 16,
        runSpacing: 10,
        children: [
          Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(title, style: const TextStyle(fontWeight: FontWeight.w500)),
              if (help != null) Text(help!, style: TextStyle(fontSize: 12, color: g.muted)),
            ],
          ),
          control,
        ],
      ),
    );
  }
}
