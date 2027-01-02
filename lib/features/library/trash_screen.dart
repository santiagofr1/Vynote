import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../core/domain/domain.dart';
import '../../core/theme/metrics.dart';
import '../../data/storage.dart';
import '../../l10n/l10n.dart';
import '../../shared/dialogs/dialogs.dart';
import '../../shared/ui/atoms/glass_panel.dart';
import '../../shared/ui/organisms/glass_background.dart';

/// La papelera de cuadernos: se restauran o se borran del todo. Los de más de [kTrashDays] días se borran solos.
class TrashScreen extends StatefulWidget {
  const TrashScreen({super.key, required this.store, required this.index});
  final Storage store;
  final NotesIndex index;

  @override
  State<TrashScreen> createState() => _TrashScreenState();
}

class _TrashScreenState extends State<TrashScreen> {
  List<TrashEntry>? _entries; // null mientras carga

  @override
  void initState() {
    super.initState();
    _reload();
  }

  Future<void> _reload() async {
    final list = await widget.store.listTrash();
    if (mounted) setState(() => _entries = list);
  }

  Future<void> _restore(TrashEntry e) async {
    await widget.store.restoreFromTrash(widget.index, e.id);
    await _reload();
    if (mounted) snack(context, context.l10n.trashRestored);
  }

  Future<void> _deleteForever(TrashEntry e) async {
    final l = context.l10n;
    if (!await confirmDelete(context, l.trashDeleteForever, l.trashDeleteForeverBody(e.name))) return;
    await widget.store.deleteFromTrash(e.id);
    await _reload();
  }

  Future<void> _emptyAll() async {
    final l = context.l10n;
    final n = _entries?.length ?? 0;
    if (!await confirmDelete(context, l.trashEmptyTitle, l.trashEmptyBody(n))) return;
    await widget.store.emptyTrash();
    await _reload();
  }

  @override
  Widget build(BuildContext context) {
    final l = context.l10n;
    final cs = Theme.of(context).colorScheme;
    final entries = _entries;
    final page = Scaffold(
      backgroundColor: desktopUi ? Colors.transparent : null,
      appBar: AppBar(
        backgroundColor: desktopUi ? Colors.transparent : null,
        title: Text(l.trashTitle),
        actions: [
          TextButton(
            key: const Key('trashEmptyAll'),
            onPressed: entries == null || entries.isEmpty ? null : _emptyAll,
            child: Text(l.trashEmptyAction),
          ),
          const SizedBox(width: 8),
        ],
      ),
      body: entries == null
          ? const SizedBox.shrink()
          : entries.isEmpty
          ? Center(
              child: Text(l.trashEmpty, key: const Key('trashEmptyText'), style: TextStyle(color: cs.onSurfaceVariant)),
            )
          : Column(
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 12, 16, 8),
                  child: Align(
                    alignment: Alignment.centerLeft,
                    child: Text(l.trashHint, style: TextStyle(color: cs.onSurfaceVariant, fontSize: 14)),
                  ),
                ),
                Expanded(
                  child: ListView(
                    children: [
                      for (final e in entries)
                        ListTile(
                          key: Key('trashItem-${e.id}'),
                          leading: const Icon(Symbols.menu_book, weight: 300),
                          title: Text(e.name),
                          subtitle: Text('${l.trashDaysLeft(e.daysLeft(DateTime.now()))} · ${l.trashSheets(e.sheets)}'),
                          trailing: Row(
                            mainAxisSize: MainAxisSize.min,
                            children: [
                              IconButton(
                                key: Key('trashRestore-${e.id}'),
                                icon: const Icon(Symbols.restore_from_trash),
                                tooltip: l.trashRestore,
                                onPressed: () => _restore(e),
                              ),
                              IconButton(
                                key: Key('trashDelete-${e.id}'),
                                icon: Icon(Symbols.delete_forever, color: cs.error),
                                tooltip: l.trashDeleteForever,
                                onPressed: () => _deleteForever(e),
                              ),
                            ],
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
    );
    if (!desktopUi) return page;
    // en la PC, la misma pantalla sobre el fondo y el panel de cristal
    return GlassBackground(
      child: Padding(padding: const EdgeInsets.all(12), child: GlassPanel(child: page)),
    );
  }
}
