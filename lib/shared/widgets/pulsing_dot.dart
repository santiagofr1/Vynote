import 'package:material_ui/material_ui.dart';

import '../../core/theme/metrics.dart';

/// Punto que late (el de "grabando").
class PulsingDot extends StatefulWidget {
  final Color color;
  const PulsingDot({super.key, required this.color});
  @override
  State<PulsingDot> createState() => _PulsingDotState();
}

class _PulsingDotState extends State<PulsingDot> with SingleTickerProviderStateMixin {
  late final pulse = AnimationController(vsync: this, duration: kPulse)..repeat(reverse: true);

  @override
  void dispose() {
    pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => FadeTransition(
    opacity: Tween(begin: .3, end: 1.0).animate(pulse),
    child: Container(
      width: 12,
      height: 12,
      decoration: BoxDecoration(color: widget.color, shape: BoxShape.circle),
    ),
  );
}
