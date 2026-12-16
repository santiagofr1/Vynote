import 'dart:convert';
import 'dart:io';

import 'package:apuntes/core/domain/version.dart';
import 'package:apuntes/platform/updates.dart';
import 'package:flutter_test/flutter_test.dart';

Map<String, dynamic> fixture() =>
    jsonDecode(File('test/fixtures/release_latest.json').readAsStringSync()) as Map<String, dynamic>;

void main() {
  test('release: versión, notas, APK y tamaño', () {
    final u = parseRelease(fixture())!;
    expect(u.version.toString(), '1.0.12');
    expect(u.notes, startsWith('- Arregla el zoom'));
    expect(u.url, endsWith('/Vynote-v1.0.12.apk'));
    expect(u.fileName, 'Vynote-v1.0.12.apk');
    expect(u.size, 52428800);
  });

  test('release: se ignora prerelease, borrador, tag raro y sin APK', () {
    expect(parseRelease({...fixture(), 'prerelease': true}), isNull);
    expect(parseRelease({...fixture(), 'draft': true}), isNull);
    expect(parseRelease({...fixture(), 'tag_name': 'nightly'}), isNull);
    expect(parseRelease({...fixture(), 'tag_name': 'v1.0.12-rc1'}), isNull);
    expect(parseRelease({...fixture(), 'assets': []}), isNull);
    expect(parseRelease({...fixture(), 'assets': 'x'}), isNull);
    expect(parseRelease({'message': 'Not Found'}), isNull);
  });

  test('release: elige el .apk aunque haya un .deb antes', () {
    final j = fixture();
    final assets = (j['assets'] as List).cast<Map<String, dynamic>>();
    final deb = {
      'name': 'vynote_1.0.12_amd64.deb',
      'size': 1,
      'browser_download_url': 'https://github.com/santiagofr1/Vynote/releases/download/v1.0.12/vynote_1.0.12_amd64.deb',
    };
    final u = parseRelease({
      ...j,
      'assets': [deb, ...assets],
    })!;
    expect(u.url, endsWith('/Vynote-v1.0.12.apk'));
    expect(
      parseRelease({
        ...j,
        'assets': [deb],
      }),
      isNull,
    );
  });

  test('release: en Android nunca elige el -foss.apk aunque venga antes', () {
    final j = fixture();
    final assets = (j['assets'] as List).cast<Map<String, dynamic>>();
    final foss = {
      'name': 'Vynote-v1.0.12-foss.apk',
      'size': 1,
      'browser_download_url': 'https://github.com/santiagofr1/Vynote/releases/download/v1.0.12/Vynote-v1.0.12-foss.apk',
    };
    final u = parseRelease({
      ...j,
      'assets': [foss, ...assets],
    })!;
    expect(u.fileName, 'Vynote-v1.0.12.apk');
    expect(
      parseRelease({
        ...j,
        'assets': [foss],
      }),
      isNull,
    );
  });

  test('release: en Linux elige el .deb y en Windows el setup.exe', () {
    const base = 'https://github.com/santiagofr1/Vynote/releases/download/v1.0.12';
    Map<String, dynamic> asset(String n, int size) => {'name': n, 'size': size, 'browser_download_url': '$base/$n'};
    final j = {
      ...fixture(),
      'assets': [
        asset('Vynote-v1.0.12.apk', 10),
        asset('vynote_1.0.12_amd64.deb', 20),
        asset('Vynote-v1.0.12-windows-setup.exe', 30),
      ],
    };
    final a = parseRelease(j)!;
    expect((a.fileName, a.size), ('Vynote-v1.0.12.apk', 10));
    final l = parseRelease(j, platform: UpdatePlatform.linux)!;
    expect(l.url, '$base/vynote_1.0.12_amd64.deb');
    expect((l.fileName, l.size), ('vynote_1.0.12_amd64.deb', 20));
    final w = parseRelease(j, platform: UpdatePlatform.windows)!;
    expect(w.url, '$base/Vynote-v1.0.12-windows-setup.exe');
    expect((w.fileName, w.size), ('Vynote-v1.0.12-windows-setup.exe', 30));
    final onlyApk = {
      ...j,
      'assets': [asset('Vynote-v1.0.12.apk', 10)],
    };
    expect(parseRelease(onlyApk, platform: UpdatePlatform.linux), isNull);
    expect(parseRelease(onlyApk, platform: UpdatePlatform.windows), isNull);
  });

  test('newerThan compara con la versión instalada', () {
    final u = parseRelease(fixture());
    expect(newerThan(u, AppVersion.tryParse('1.0.11')), isNotNull);
    expect(newerThan(u, AppVersion.tryParse('1.0.12')), isNull);
    expect(newerThan(u, AppVersion.tryParse('1.0.13')), isNull);
    expect(newerThan(u, null), isNull);
    expect(newerThan(null, AppVersion.tryParse('1.0.0')), isNull);
  });

  test('prefs: valores por defecto, ida y vuelta y plazo de 24 h', () {
    final p = UpdatePrefs.from(null);
    expect(p.auto, isTrue);
    expect(p.skipped, isNull);
    final now = DateTime(2026, 1, 10, 12);
    expect(p.due(now), isTrue); // nunca se buscó
    p.lastCheck = now.subtract(const Duration(hours: 23)).millisecondsSinceEpoch;
    expect(p.due(now), isFalse);
    p.lastCheck = now.subtract(const Duration(hours: 25)).millisecondsSinceEpoch;
    expect(p.due(now), isTrue);
    p.auto = false;
    expect(p.due(now), isFalse);
    final back = UpdatePrefs.from(p.toJson()..['updSkipped'] = '1.0.7');
    expect(back.auto, isFalse);
    expect(back.lastCheck, p.lastCheck);
    expect(back.skipped, '1.0.7');
  });

  group('userNotes', () {
    test('filtra metadatos, merges de main, tests y docs; limpia Merge feat/x', () {
      const body =
          '- Merge feat/zoom: arregla el zoom\n'
          '- Merge fix/pdf: Exporta mejor\n'
          '- Merge main into feat/a\n- Merge branch x\n- Tests de zoom\n- test: algo\n'
          '- Pendientes al día\n- README nuevo\n- docs: guía\n- Docs varias\n'
          '- Arregla el zoom\n- Arregla el zoom\n\n'
          '**APK:** Vynote-v1.0.6.apk\n**Código de versión:** 7';
      expect(userNotes(body), ['Arregla el zoom', 'Exporta mejor']);
    });
    test('vacío', () => expect(userNotes('**APK:** x\n\ntexto suelto'), isEmpty));
  });
}
