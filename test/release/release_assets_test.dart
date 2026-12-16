// Ata el actualizador a la release real: lee de .github/workflows/release.yml los archivos que se publican y
// comprueba que en cada plataforma el actualizador elige su instalador y nunca otro archivo (por ejemplo el APK sin
// Google). Si la release suma un archivo nuevo, este test falla hasta que se lo anote acá, a propósito, después de
// revisar que el actualizador no lo pueda confundir.
import 'dart:io';

import 'package:apuntes/core/domain/version.dart';
import 'package:apuntes/platform/update_release.dart';
import 'package:flutter_test/flutter_test.dart';

/// Archivos de la release que no son el instalador de ninguna plataforma (con la versión como `{v}`). Ninguno puede
/// terminar en `.apk`: los actualizadores hasta la 1.9.0 bajan el primer `.apk` que encuentran.
const _notInstallers = <String>{};

/// Los nombres de archivo de la lista FILES del paso "Archivos de la release", con [v] como versión.
List<String> releaseFiles(String v) {
  final yml = File('.github/workflows/release.yml').readAsStringSync();
  final start = yml.indexOf('echo "FILES<<EOF"');
  if (start < 0) throw StateError('no está la lista FILES en release.yml');
  final end = yml.indexOf('echo "EOF"', start);
  final block = yml.substring(start, end);
  return [
    for (final m in RegExp(r'echo "out/[^/"]+/([^"]+)"').allMatches(block))
      m.group(1)!.replaceAll(r'${VERSION_NAME}', v),
  ];
}

Map<String, dynamic> release(String v, List<String> names) => {
  'tag_name': 'v$v',
  'body': '- algo',
  'assets': [
    for (final n in names) {'name': n, 'size': 1, 'browser_download_url': 'https://example.com/$n'},
  ],
};

void main() {
  const v = '1.0.12';
  final version = AppVersion.tryParse(v)!;
  final files = releaseFiles(v);

  test('release.yml publica un instalador por plataforma y nada desconocido', () {
    final installers = {for (final p in UpdatePlatform.values) installerName(p, version)};
    final others = {for (final n in _notInstallers) n.replaceAll('{v}', v)};
    expect(files, containsAll(installers));
    for (final f in files) {
      expect(
        installers.contains(f) || others.contains(f),
        isTrue,
        reason:
            'release.yml publica "$f", que el actualizador no conoce: revisá que no lo pueda tomar por un '
            'instalador y anotalo en _notInstallers',
      );
    }
  });

  test('la release lleva un solo .apk (los actualizadores hasta la 1.9.0 bajan el primero que encuentran)', () {
    expect(
      [
        for (final f in files)
          if (f.toLowerCase().endsWith('.apk')) f,
      ],
      ['Vynote-v$v.apk'],
    );
  });

  test('en cada plataforma el actualizador elige su instalador, en cualquier orden de los archivos', () {
    for (var r = 0; r < files.length; r++) {
      for (final order in [files, files.reversed.toList()]) {
        final names = [...order.skip(r), ...order.take(r)];
        for (final p in UpdatePlatform.values) {
          final u = parseRelease(release(v, names), platform: p);
          expect(u?.fileName, installerName(p, version), reason: '$p con $names');
          expect(u?.url, 'https://example.com/${installerName(p, version)}', reason: '$p con $names');
        }
      }
    }
  });

  test('sin su instalador no hay actualización, aunque haya otros archivos parecidos', () {
    final others = ['Vynote-v$v-foss.apk', 'Vynote-v$v.apk.sha256', 'vynote_${v}_arm64.deb', 'Vynote-v$v-setup.exe'];
    for (final p in UpdatePlatform.values) {
      expect(parseRelease(release(v, others), platform: p), isNull, reason: '$p');
    }
  });
}
