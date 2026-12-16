// Chequeo después de publicar (lo corre el job `publish` de .github/workflows/release.yml):
//   dart tool/check_release.dart release.json
// Con el JSON del release recién publicado, comprueba que el actualizador de cada plataforma elegiría su instalador y
// nunca otro archivo (por ejemplo el APK sin Google). Usa el mismo código que la app (lib/platform/update_release.dart).
// Imprime el nombre del APK elegido para Android, así el workflow lo baja y revisa que traiga ML Kit. Sale con 1 si algo
// no cierra.
import 'dart:convert';
import 'dart:io';

import 'package:apuntes/platform/update_release.dart';

void main(List<String> args) {
  final json = jsonDecode(File(args.single).readAsStringSync()) as Map<String, dynamic>;
  final names = [for (final a in json['assets'] as List) '${(a as Map)['name']}'];
  final errors = <String>[];

  final android = parseRelease(json);
  if (android == null) {
    stderr.writeln('Android no encuentra su APK en $names');
    exit(1);
  }
  final v = android.version;
  if (android.fileName != installerName(UpdatePlatform.android, v) || android.fileName.contains('foss')) {
    errors.add('Android elige ${android.fileName}');
  }
  if (!android.url.endsWith('/${installerName(UpdatePlatform.android, v)}')) {
    errors.add('Android baja ${android.url}');
  }
  // los actualizadores hasta la 1.9.0 bajan el primer `.apk` de la lista: tiene que haber uno solo
  final apks = [
    for (final n in names)
      if (n.toLowerCase().endsWith('.apk')) n,
  ];
  if (apks.length != 1) errors.add('hay ${apks.length} .apk ($apks): los actualizadores viejos pueden bajar otro');
  final linux = parseRelease(json, platform: UpdatePlatform.linux);
  if (linux?.fileName != installerName(UpdatePlatform.linux, v)) errors.add('Linux elige ${linux?.fileName}');
  // el .exe puede faltar (la release sale igual sin él), pero si está tiene que ser ese
  if (names.any((n) => n.endsWith('.exe'))) {
    final win = parseRelease(json, platform: UpdatePlatform.windows);
    if (win?.fileName != installerName(UpdatePlatform.windows, v)) errors.add('Windows elige ${win?.fileName}');
  }

  if (errors.isNotEmpty) {
    stderr.writeln('El actualizador elegiría mal (archivos: $names):\n${errors.join('\n')}');
    exit(1);
  }
  stdout.writeln(android.fileName);
}
