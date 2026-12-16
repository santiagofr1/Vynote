import '../core/domain/version.dart';

/// Plataformas donde la app se actualiza sola.
enum UpdatePlatform { android, linux, windows }

/// Una versión nueva publicada en GitHub Releases.
class UpdateInfo {
  const UpdateInfo({
    required this.version,
    required this.notes,
    required this.url,
    required this.fileName,
    required this.size,
  });
  final AppVersion version;
  final String notes;
  final String url;
  final String fileName; // nombre del asset (.apk, .deb o .exe)
  final int size; // bytes del instalador (0 = desconocido)
}

/// El nombre exacto del instalador de [platform] para la versión [v], el mismo que publica
/// `.github/workflows/release.yml`. Se compara entero, nunca por terminación: así ningún otro archivo de la release (por
/// ejemplo el APK sin Google, `-foss.apk`) puede tomarse por el instalador.
String installerName(UpdatePlatform platform, AppVersion v) => switch (platform) {
  UpdatePlatform.android => 'Vynote-v$v.apk',
  UpdatePlatform.linux => 'vynote_${v}_amd64.deb',
  UpdatePlatform.windows => 'Vynote-v$v-windows-setup.exe',
};

/// Del JSON de un release de GitHub a [UpdateInfo]. Null si es borrador o prerelease, si el tag no es `v<x>.<y>.<z>`
/// o si no trae el instalador de la plataforma con su nombre exacto ([installerName]).
UpdateInfo? parseRelease(Map<String, dynamic> json, {UpdatePlatform platform = UpdatePlatform.android}) {
  if (json['draft'] == true || json['prerelease'] == true) return null;
  final v = AppVersion.tryParse(json['tag_name'] as String?);
  if (v == null) return null;
  final assets = json['assets'];
  if (assets is! List) return null;
  final want = installerName(platform, v);
  for (final a in assets) {
    if (a is! Map) continue;
    final name = a['name'], url = a['browser_download_url'];
    if (name != want || url is! String) continue;
    final size = a['size'];
    return UpdateInfo(
      version: v,
      notes: ((json['body'] as String?) ?? '').trim(),
      url: url,
      fileName: want,
      size: size is int ? size : 0,
    );
  }
  return null;
}
