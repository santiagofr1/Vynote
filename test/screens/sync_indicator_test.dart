import 'dart:io';

import 'package:apuntes/data/storage.dart';
import 'package:apuntes/features/library/sync_indicator.dart';
import 'package:apuntes/sync/sync_controller.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../helpers/fake_backend.dart';
import '../helpers/fake_remote_store.dart';
import '../helpers/l10n_app.dart';

class _FakeSync extends SyncController {
  _FakeSync(Storage store, this.fake) : super(store: store, backend: FakeBackend(FakeRemoteStore()));
  SyncStatus fake;
  @override
  SyncStatus get status => fake;
}

/// El indicador de las barras: avisa si no hay cuenta o si la sesión venció (píldora, o solo ícono si es compacto).
void main() {
  late Directory root;
  setUp(() => root = Directory.systemTemp.createTempSync('apuntes_test_sync_ind'));
  tearDown(() => root.deleteSync(recursive: true));

  Future<int> pump(WidgetTester t, SyncStatus st, {bool compact = false}) async {
    final sync = _FakeSync(Storage(root: root), st);
    addTearDown(sync.dispose);
    var taps = 0;
    await t.pumpWidget(
      l10nApp(Scaffold(body: SyncIndicator(sync: sync, compact: compact, onTap: () => taps++))),
    );
    return taps;
  }

  testWidgets('sesión vencida: píldora con texto y tocarla llama onTap', (t) async {
    var taps = 0;
    final sync = _FakeSync(Storage(root: root), SyncStatus.expired);
    addTearDown(sync.dispose);
    await t.pumpWidget(l10nApp(Scaffold(body: SyncIndicator(sync: sync, onTap: () => taps++))));
    expect(find.text('Volvé a conectar'), findsOneWidget);
    await t.tap(find.byKey(const Key('syncIndicator')));
    expect(taps, 1);
  });

  testWidgets('error: píldora con el texto corto', (t) async {
    await pump(t, SyncStatus.error);
    expect(find.text('Error al sincronizar'), findsOneWidget);
    expect(find.byKey(const Key('syncIndicator')), findsOneWidget);
  });

  testWidgets('compacto: sin texto pero con la key', (t) async {
    await pump(t, SyncStatus.expired, compact: true);
    expect(find.text('Volvé a conectar'), findsNothing);
    expect(find.byKey(const Key('syncIndicator')), findsOneWidget);
    expect(find.byIcon(Symbols.sync_problem), findsOneWidget);
  });

  testWidgets('sin cuenta: ícono con la key', (t) async {
    await pump(t, SyncStatus.signedOut);
    expect(find.byKey(const Key('syncIndicator')), findsOneWidget);
    expect(find.byIcon(Symbols.no_accounts), findsOneWidget);
  });

  testWidgets('off: no se ve nada', (t) async {
    await pump(t, SyncStatus.off);
    expect(find.byKey(const Key('syncIndicator')), findsNothing);
  });
}
