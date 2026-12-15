import 'package:material_ui/material_ui.dart';

/// Corte entre grupos de botones de la cinta de escritorio. Dentro de [RibbonGroups] marca dónde termina un grupo y
/// empieza el otro (no se dibuja); suelto es una raya vertical (p. ej. entre las pestañas y el contenido).
class DeskDivider extends StatelessWidget {
  const DeskDivider({super.key});

  @override
  Widget build(BuildContext context) => Container(
    width: 1,
    height: 22,
    margin: const EdgeInsets.symmetric(horizontal: 8),
    color: Theme.of(context).colorScheme.outlineVariant,
  );
}

/// Un widget de la cinta que ya arma sus propios grupos: [RibbonGroups] no lo mete dentro de otro.
mixin RibbonGrouped on Widget {}

/// Una fila de grupos de la cinta: [children] se corta en cada [DeskDivider] y cada tramo va sobre un fondo suave y
/// redondeado, así se ve dónde termina cada grupo sin sumar otro renglón (#55).
class RibbonGroups extends StatelessWidget {
  const RibbonGroups({super.key, required this.children});
  final List<Widget> children;

  /// Espacio entre un grupo y el siguiente.
  static const gap = 6.0;

  @override
  Widget build(BuildContext context) {
    final chunks = <List<Widget>>[[]];
    for (final w in children) {
      if (w is DeskDivider) {
        chunks.add([]);
      } else {
        chunks.last.add(w);
      }
    }
    final groups = [
      for (final c in chunks.where((c) => c.isNotEmpty))
        c.length == 1 && c.single is RibbonGrouped ? c.single : RibbonGroup(children: c),
    ];
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        for (final (i, g) in groups.indexed) ...[if (i > 0) const SizedBox(width: gap), g],
      ],
    );
  }
}

/// Un grupo de botones de la cinta: fondo apenas distinto del de la cinta, en claro y en oscuro.
class RibbonGroup extends StatelessWidget {
  const RibbonGroup({super.key, required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    return Container(
      height: 36,
      padding: const EdgeInsets.symmetric(horizontal: 2),
      decoration: BoxDecoration(
        color: cs.onSurface.withValues(alpha: .05),
        borderRadius: BorderRadius.circular(9),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: children),
    );
  }
}
