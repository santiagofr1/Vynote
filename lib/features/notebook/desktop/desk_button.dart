import 'package:flutter/material.dart';

import '../../../core/theme/metrics.dart';

/// Botón de 32 px de la cinta de escritorio: solo ícono o ícono + texto. Elegido = fondo secondaryContainer.
/// Sin [onPressed] queda deshabilitado (atenuado).
class DeskButton extends StatelessWidget {
  const DeskButton({
    super.key,
    required this.icon,
    required this.tooltip,
    required this.onPressed,
    this.label,
    this.selected = false,
    this.fill = false,
  });
  final IconData icon;
  final String tooltip;
  final VoidCallback? onPressed;

  /// Texto al lado del ícono (null = solo ícono).
  final String? label;
  final bool selected;

  /// Ícono relleno (ej. marcador puesto).
  final bool fill;

  @override
  Widget build(BuildContext context) {
    final cs = Theme.of(context).colorScheme;
    final on = onPressed != null;
    final fg = !on
        ? cs.onSurface.withValues(alpha: .38)
        : selected
        ? cs.onSecondaryContainer
        : cs.onSurfaceVariant;
    return Tooltip(
      message: tooltip,
      waitDuration: kTooltipWait,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 1),
        child: Material(
          color: selected ? cs.secondaryContainer : Colors.transparent,
          borderRadius: BorderRadius.circular(7),
          child: InkWell(
            borderRadius: BorderRadius.circular(7),
            onTap: onPressed,
            child: Container(
              height: 32,
              constraints: const BoxConstraints(minWidth: 32),
              padding: EdgeInsets.symmetric(horizontal: label == null ? 6 : 9),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                mainAxisAlignment: MainAxisAlignment.center,
                children: [
                  Icon(icon, size: 20, weight: selected ? 400 : 300, fill: fill ? 1 : 0, color: fg),
                  if (label != null) ...[
                    const SizedBox(width: 6),
                    Text(
                      label!,
                      style: TextStyle(fontSize: 13, fontWeight: selected ? FontWeight.w500 : FontWeight.w400, color: fg),
                    ),
                  ],
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

/// Separador vertical entre grupos de botones de la cinta.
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
