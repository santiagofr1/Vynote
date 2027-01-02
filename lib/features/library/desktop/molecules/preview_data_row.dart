import 'package:material_ui/material_ui.dart';

import '../../../../core/theme/glass_style.dart';

/// Un dato de la vista previa: nombre a la izquierda y valor a la derecha.
class PreviewDataRow extends StatelessWidget {
  const PreviewDataRow({super.key, required this.label, required this.value});
  final String label, value;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    return Container(
      padding: const EdgeInsets.symmetric(vertical: 5),
      decoration: BoxDecoration(border: Border(bottom: BorderSide(color: g.divider))),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(label, style: TextStyle(fontSize: 12, color: g.muted)),
          const SizedBox(width: 10),
          Expanded(
            child: Text(value, textAlign: TextAlign.right, style: TextStyle(fontSize: 12, color: g.text)),
          ),
        ],
      ),
    );
  }
}
