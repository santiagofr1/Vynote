import 'package:material_ui/material_ui.dart';

import '../../../../core/domain/domain.dart';
import '../../../../core/theme/glass_style.dart';
import '../../../../l10n/l10n.dart';
import '../../search.dart';
import '../atoms/side_note.dart';
import '../molecules/index_row.dart';

/// Buscar por número de hoja o por texto: la hoja pedida, los títulos del índice y los textos, notas y nombres de hoja.
class SearchTab extends StatelessWidget {
  const SearchTab({
    super.key,
    required this.nb,
    required this.controller,
    required this.hits,
    required this.sheetCount,
    required this.sheetCard,
    required this.onChanged,
    required this.onHit,
    required this.onOpenEntry,
    required this.onOpenSheet,
  });
  final Notebook nb;
  final TextEditingController controller;
  final List<SearchHit> hits;
  final int sheetCount;

  /// La miniatura de la hoja [k] (la arma quien tiene las miniaturas).
  final Widget Function(int k) sheetCard;
  final ValueChanged<String> onChanged;
  final ValueChanged<SearchHit> onHit;
  final ValueChanged<OutlineEntry> onOpenEntry;
  final ValueChanged<int> onOpenSheet;

  @override
  Widget build(BuildContext context) {
    final g = GlassStyle.from(context);
    final l = context.l10n;
    final q = controller.text.trim().toLowerCase();
    final n = int.tryParse(q);
    final sheet = n != null && n >= 1 && n <= sheetCount ? n - 1 : null;
    final heads = q.isEmpty
        ? const <OutlineEntry>[]
        : [
            for (final e in buildOutline(nb))
              if (e.title.toLowerCase().contains(q)) e,
          ];
    UnderlineInputBorder line(Color c, double w) => UnderlineInputBorder(borderSide: BorderSide(color: c, width: w));
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
          child: TextField(
            key: const Key('deskSideSearch'),
            controller: controller,
            autofocus: true,
            style: TextStyle(fontSize: 13, color: g.text),
            decoration: InputDecoration(
              isDense: true,
              hintText: l.deskSideSearchHint,
              hintStyle: TextStyle(fontSize: 13, color: g.muted),
              contentPadding: const EdgeInsets.symmetric(vertical: 8),
              border: line(g.divider, 1),
              enabledBorder: line(g.divider, 1),
              focusedBorder: line(Theme.of(context).colorScheme.primary, 2),
            ),
            onChanged: onChanged,
            onSubmitted: (_) {
              if (sheet != null) {
                onOpenSheet(sheet);
              } else if (heads.isNotEmpty) {
                onOpenEntry(heads.first);
              } else if (hits.isNotEmpty) {
                onHit(hits.first);
              }
            },
          ),
        ),
        Expanded(
          child: q.isEmpty
              ? Align(alignment: Alignment.topCenter, child: SideNote(l.deskSideSearchEmpty))
              : ListView(
                  padding: const EdgeInsets.only(bottom: 12),
                  children: [
                    if (sheet != null)
                      Padding(
                        key: const Key('deskSearchSheet'),
                        padding: const EdgeInsets.symmetric(vertical: 8),
                        child: Center(child: sheetCard(sheet)),
                      ),
                    for (final e in heads)
                      IndexRow(key: Key('deskSearchEntry-${e.headingId}'), entry: e, onOpen: () => onOpenEntry(e)),
                    for (final h in hits)
                      InkWell(
                        key: Key('hit-${h.id ?? h.meta.id}'),
                        onTap: () => onHit(h),
                        child: Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 8),
                          decoration: BoxDecoration(border: Border(bottom: BorderSide(color: g.divider))),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                h.meta.title.isEmpty
                                    ? l.sheetLabel(h.sheet + 1)
                                    : l.sheetLabelTitled(h.sheet + 1, h.meta.title),
                                style: TextStyle(fontSize: 12.5, fontWeight: FontWeight.w500, color: g.text),
                              ),
                              Text(
                                h.id == null ? l.searchTitleSnippet(h.meta.title) : h.snippet,
                                maxLines: 2,
                                overflow: TextOverflow.ellipsis,
                                style: TextStyle(fontSize: 12, color: g.muted),
                              ),
                            ],
                          ),
                        ),
                      ),
                    if (sheet == null && heads.isEmpty && hits.isEmpty) SideNote(l.deskSideNoResults),
                  ],
                ),
        ),
      ],
    );
  }
}
