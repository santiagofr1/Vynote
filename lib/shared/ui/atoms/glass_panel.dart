import 'package:material_ui/material_ui.dart';

import '../../../core/theme/glass_style.dart';

/// Panel de cristal: relleno translúcido y un borde fino. Se separa del fondo por el tono, sin sombra ni brillo. Sin
/// desenfoque: sobre las manchas suaves se ve igual y no cuesta nada.
class GlassPanel extends StatelessWidget {
  const GlassPanel({super.key, required this.child, this.radius = kGlassPanelRadius, this.padding, this.width, this.height});

  final Widget child;
  final double radius;
  final EdgeInsetsGeometry? padding;
  final double? width, height;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    final corners = BorderRadius.circular(radius);
    return Container(
      width: width,
      height: height,
      decoration: BoxDecoration(gradient: g.fill, borderRadius: corners),
      // el borde va encima para que lo de adentro no lo tape
      foregroundDecoration: BoxDecoration(
        borderRadius: corners,
        border: Border.all(color: g.edge),
      ),
      // Material transparente: las salpicaduras de lo que va adentro se dibujan sobre el cristal
      child: Material(
        type: MaterialType.transparency,
        borderRadius: corners,
        clipBehavior: Clip.antiAlias,
        child: padding == null ? child : Padding(padding: padding!, child: child),
      ),
    );
  }
}
