import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/theme/glass_style.dart';
import '../atoms/glass_icon_button.dart';
import '../atoms/glass_panel.dart';
import '../molecules/nav_item.dart';
import 'glass_background.dart';

/// Una sección de [SideNavWindow].
typedef NavSection = ({String id, IconData icon, String label, Widget body});

/// Ventana (dentro de un diálogo) con las secciones a la izquierda y el contenido de la elegida a la derecha.
class SideNavWindow extends StatefulWidget {
  const SideNavWindow({
    super.key,
    required this.title,
    required this.sections,
    required this.closeTooltip,
    required this.onClose,
    this.titleKey,
    this.navKeyPrefix = 'nav',
    this.closeKey,
  });

  final String title;
  final List<NavSection> sections;
  final String closeTooltip;
  final VoidCallback onClose;
  final Key? titleKey, closeKey;

  /// Cada item de la navegación lleva la key `<prefijo>-<id>`.
  final String navKeyPrefix;

  @override
  State<SideNavWindow> createState() => _SideNavWindowState();
}

class _SideNavWindowState extends State<SideNavWindow> {
  late String _id = widget.sections.first.id;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    final section = widget.sections.firstWhere((s) => s.id == _id, orElse: () => widget.sections.first);
    return Dialog(
      backgroundColor: Colors.transparent,
      elevation: 0,
      insetPadding: const EdgeInsets.all(20),
      child: SizedBox(
        width: 780,
        height: 520,
        child: DecoratedBox(
          decoration: BoxDecoration(borderRadius: BorderRadius.circular(kGlassPanelRadius), boxShadow: g.floatingShadow),
          child: ClipRRect(
            borderRadius: BorderRadius.circular(kGlassPanelRadius),
            child: GlassBackground(
              child: GlassPanel(
                child: DefaultTextStyle.merge(
                  style: TextStyle(color: g.text),
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      Container(
                        width: MediaQuery.sizeOf(context).width < 640 ? 150 : 210,
                        padding: const EdgeInsets.fromLTRB(10, 14, 10, 14),
                        decoration: BoxDecoration(border: Border(right: BorderSide(color: g.divider))),
                        child: ListView(
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(10, 2, 10, 12),
                              child: Text(
                                widget.title,
                                key: widget.titleKey,
                                style: const TextStyle(fontSize: 17, fontWeight: FontWeight.w600),
                              ),
                            ),
                            for (final s in widget.sections)
                              Padding(
                                padding: const EdgeInsets.only(bottom: 2),
                                child: NavItem(
                                  key: Key('${widget.navKeyPrefix}-${s.id}'),
                                  icon: s.icon,
                                  label: s.label,
                                  selected: s.id == section.id,
                                  onTap: () => setState(() => _id = s.id),
                                ),
                              ),
                          ],
                        ),
                      ),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Padding(
                              padding: const EdgeInsets.fromLTRB(22, 12, 14, 8),
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(
                                      section.label,
                                      style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600),
                                    ),
                                  ),
                                  GlassIconButton(
                                    key: widget.closeKey,
                                    icon: Symbols.close,
                                    tooltip: widget.closeTooltip,
                                    onPressed: widget.onClose,
                                  ),
                                ],
                              ),
                            ),
                            Expanded(
                              // una key por sección: cada una arranca arriba
                              child: SingleChildScrollView(
                                key: ValueKey(section.id),
                                padding: const EdgeInsets.fromLTRB(2, 0, 2, 18),
                                child: section.body,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
