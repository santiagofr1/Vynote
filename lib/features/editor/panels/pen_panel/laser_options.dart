part of 'pen_panel.dart';

/// Opciones del puntero láser: solo el color (favoritos y selector).
class _LaserPanel extends StatefulWidget {
  final ToolState ts;
  final VoidCallback onChange;
  const _LaserPanel({required this.ts, required this.onChange});
  @override
  State<_LaserPanel> createState() => _LaserPanelState();
}

class _LaserPanelState extends State<_LaserPanel> with _PanelParts<_LaserPanel> {
  ToolState get ts => widget.ts;

  void _set(VoidCallback f) {
    setState(f);
    widget.onChange();
  }

  @override
  Widget build(BuildContext context) {
    return SingleChildScrollView(
      padding: const EdgeInsets.fromLTRB(18, 16, 18, 18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(context.l10n.penPanelLaser, style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w700)),
          const SizedBox(height: 12),
          _favSection(ts, _set),
          const SizedBox(height: 12),
          ColorChooser(
            color: ts.laser.color,
            format: ts.colorFormat,
            onFormat: (f) => _set(() => ts.colorFormat = f),
            onPick: (hex, {required fromWheel}) => _set(() => ts.setColor(hex)),
            onEyedropper: () => Navigator.of(context).pop(EyeTarget.tool),
          ),
        ],
      ),
    );
  }
}
