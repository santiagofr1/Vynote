import 'package:material_ui/material_ui.dart';

import '../../../core/theme/glass_style.dart';
import '../../../core/theme/metrics.dart';

/// Opciones excluyentes en una tira. Con [keyPrefix], cada una lleva la key `<prefijo>-<valor>`.
class GlassSegmented<T extends Object> extends StatelessWidget {
  const GlassSegmented({
    super.key,
    required this.options,
    required this.value,
    required this.onChanged,
    this.keyPrefix,
  });

  /// `(valor, texto)`.
  final List<(T, String)> options;
  final T value;
  final ValueChanged<T> onChanged;
  final String? keyPrefix;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    return Container(
      padding: const EdgeInsets.all(3),
      decoration: BoxDecoration(color: g.track, borderRadius: BorderRadius.circular(kGlassControlRadius)),
      child: Wrap(
        spacing: 2,
        runSpacing: 2,
        children: [
          for (final (v, label) in options)
            Semantics(
              key: keyPrefix == null ? null : Key('$keyPrefix-${v is Enum ? v.name : v}'),
              button: true,
              selected: v == value,
              child: AnimatedContainer(
                duration: kFastAnim,
                decoration: BoxDecoration(
                  color: v == value ? g.selected : g.selected.withValues(alpha: 0),
                  borderRadius: BorderRadius.circular(kGlassControlRadius),
                ),
                child: Material(
                  type: MaterialType.transparency,
                  child: InkWell(
                    borderRadius: BorderRadius.circular(kGlassControlRadius),
                    onTap: () => onChanged(v),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 11, vertical: 6),
                      child: Text(
                        label,
                        style: TextStyle(
                          fontSize: 13,
                          color: g.text,
                          fontWeight: v == value ? FontWeight.w600 : FontWeight.w400,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}
