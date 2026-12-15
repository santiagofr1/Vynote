import 'dart:async';
import 'dart:io';
import 'dart:typed_data';

import 'package:crypto/crypto.dart';
import 'package:googleapis/drive/v3.dart' as drive;
import 'package:googleapis_auth/googleapis_auth.dart' show AccessDeniedException, ServerRequestFailedException;
import 'package:http/http.dart' as http;

import '../core/log.dart';
import '../data/sync_paths.dart';
import 'e2e_crypto.dart' show kCryptoFile;
import 'remote_store.dart';

const _folderMime = 'application/vnd.google-apps.folder';

/// Desde este tamaño se sube con la subida reanudable de Drive (por partes, con reintento de la parte que falle); más
/// chico, en un solo pedido (multipart). Google recomienda multipart hasta 5 MB: con audios importados o fotos grandes el
/// pedido único se corta con facilidad en una conexión de tablet.
const kResumableFrom = 5 * 1024 * 1024;

/// Tamaño de cada parte de la subida reanudable (múltiplo de 256 KiB).
const kUploadChunk = 4 * 1024 * 1024;

const _fields = 'id,name,mimeType,md5Checksum,modifiedTime,createdTime,parents';

class _Node {
  final String id;
  final String name;
  final String? parent;
  final bool folder;
  String? md5;
  final int modified, created;
  _Node(this.id, this.name, this.parent, this.folder, this.md5, this.modified, this.created);

  factory _Node.from(drive.File f) => _Node(
    f.id!,
    f.name ?? '',
    (f.parents?.isNotEmpty ?? false) ? f.parents!.first : null,
    f.mimeType == _folderMime,
    f.md5Checksum,
    f.modifiedTime?.millisecondsSinceEpoch ?? 0,
    f.createdTime?.millisecondsSinceEpoch ?? 0,
  );
}

/// [RemoteStore] sobre Google Drive (API v3) con el permiso `drive.file`: la app solo ve lo que ella misma creó. Todo
/// vive en una carpeta [rootName] de "Mi unidad", con la misma estructura que los datos locales.
/// [client] ya viene autenticado (ver google_auth.dart).
///
/// Mantiene en memoria un mapa id → nodo de todo lo que la app tiene en Drive; las rutas salen de ahí. Los deltas usan
/// la API de cambios (`changes.list` con un `startPageToken`).
///
/// Se prueba contra el Drive real con `DRIVE=1 tool/run_tests.sh` (integration_test/drive_real_test.dart).
class DriveRemoteStore implements RemoteStore, PurgingRemoteStore {
  DriveRemoteStore(http.Client client, {this.rootName = kDefaultRoot}) : _api = drive.DriveApi(client);

  /// La carpeta de Drive. Los builds de desarrollo (debug, como "Vynote Test") usan otra para no tocar los cuadernos reales.
  static const kDefaultRoot = bool.fromEnvironment('dart.vm.product') ? 'Vynote' : 'Vynote Test';
  final drive.DriveApi _api;
  final String rootName;

  final _nodes = <String, _Node>{};

  /// Si el mapa de Drive ya se cargó (para no recargarlo en download/upload/delete).
  bool _loaded = false;

  /// Si ya se le entregó al motor un listado COMPLETO. Es distinto de `_loaded`: un `download('crypto.json')` previo carga
  /// el mapa sin que el motor se entere de lo que cambió en Drive antes, y su `SyncState.remote` quedaría desfasado.
  bool _listed = false;
  String? _rootId;

  // ------------------------------------------------------------------ errores

  Future<T> _g<T>(Future<T> Function() f) async {
    try {
      return await f();
    } on RemoteException {
      rethrow;
    } on drive.DetailedApiRequestError catch (e) {
      final s = e.status ?? 0;
      if (s == 401) throw const RemoteAuthException();
      if (s == 404) throw const RemoteNotFoundException();
      if (s == 403 && (e.message ?? '').toLowerCase().contains('rate')) {
        throw const RemoteException('Google pide esperar un rato (límite de uso)');
      }
      if (s == 403) throw const RemoteAuthException('Google no dejó acceder a Drive. Volvé a conectar.');
      if (s == 429 || s >= 500) throw RemoteOfflineException('Drive no responde ($s)');
      throw RemoteException('Error de Drive ($s): ${e.message}');
    } on ServerRequestFailedException catch (e) {
      // Falla al renovar el token de acceso (googleapis_auth). 400/401 = el refresh token venció o lo revocaron
      // (invalid_grant, invalid_client, unauthorized_client): hay que volver a conectar.
      final s = e.statusCode ?? 0;
      if (s == 400 || s == 401) {
        final c = e.responseContent;
        Log.w('sync', 'no se pudo renovar la sesión de Google (${c is Map ? c['error'] : s})');
        throw const RemoteAuthException();
      }
      if (s == 429 || s >= 500) throw RemoteOfflineException('Google no responde ($s)');
      throw RemoteException('No se pudo renovar la sesión de Google ($s)');
    } on AccessDeniedException {
      throw const RemoteAuthException();
    } on SocketException catch (e) {
      throw RemoteOfflineException('Sin conexión ($e)');
    } on http.ClientException catch (e) {
      throw RemoteOfflineException('Sin conexión ($e)');
    } on TimeoutException catch (e) {
      throw RemoteOfflineException('Sin conexión ($e)');
    } on HandshakeException catch (e) {
      throw RemoteOfflineException('Sin conexión ($e)');
    }
  }

  // ------------------------------------------------------------------ mapa de lo que hay en Drive

  Future<void> _ensureLoaded() async {
    if (!_loaded) await _loadAll();
  }

  /// Lista TODO lo que la app tiene en Drive (con `drive.file` son solo sus archivos) y arma [_nodes] y [_rootId].
  Future<void> _loadAll() async {
    final nodes = <String, _Node>{};
    String? page;
    do {
      final r = await _api.files.list(
        q: 'trashed = false',
        spaces: 'drive',
        pageSize: 1000,
        pageToken: page,
        $fields: 'nextPageToken,files($_fields)',
      );
      for (final f in r.files ?? <drive.File>[]) {
        if (f.id != null) nodes[f.id!] = _Node.from(f);
      }
      page = r.nextPageToken;
    } while (page != null);
    _nodes
      ..clear()
      ..addAll(nodes);
    _loaded = true;
    _pickRoot();
  }

  /// La carpeta raíz: la `Vynote` más vieja cuyo padre no es nada de lo que la app creó (o sea, está en Mi unidad).
  void _pickRoot() {
    final c = [
      for (final n in _nodes.values)
        if (n.folder && n.name == rootName && (n.parent == null || !_nodes.containsKey(n.parent))) n,
    ]..sort((a, b) => a.created.compareTo(b.created));
    _rootId = c.isEmpty ? null : c.first.id;
  }

  /// La ruta de [n] relativa a la raíz, o null si no cuelga de ella.
  String? _pathOf(_Node n) {
    final parts = <String>[];
    var cur = n;
    for (var i = 0; i < 16; i++) {
      if (cur.id == _rootId) return parts.reversed.join('/');
      parts.add(cur.name);
      final p = cur.parent == null ? null : _nodes[cur.parent];
      if (p == null) return null;
      cur = p;
    }
    return null;
  }

  /// ruta → archivo de todo lo que cuelga de la raíz y es sincronizable. Si hay dos con la misma ruta (dos
  /// dispositivos crearon el mismo archivo a la vez) gana el modificado más recientemente.
  Map<String, _Node> _snapshot() {
    final out = <String, _Node>{};
    if (_rootId == null) return out;
    for (final n in _nodes.values) {
      if (n.folder) continue;
      final p = _pathOf(n);
      if (p == null || !(isSyncPath(p) || p == kCryptoFile)) continue;
      final prev = out[p];
      if (prev == null || n.modified > prev.modified) out[p] = n;
    }
    return out;
  }

  RemoteFile _rf(String p, _Node n) => RemoteFile(p, n.md5 ?? '', n.modified);

  // ------------------------------------------------------------------ RemoteStore

  @override
  Future<RemoteChanges> changes(String? token) => _g(() async {
    // Sin token, o proceso nuevo (todavía no se le entregó un listado al motor): listado COMPLETO. Con un delta no
    // alcanza: lo cambiado o borrado mientras la app no corría no figura en el mapa recién cargado y nunca saldría
    // en el delta. Ojo: no vale mirar `_loaded`, el mapa ya puede estar cargado por un download previo (crypto.json).
    if (token == null || !_listed) return _fullListing();
    final before = {for (final e in _snapshot().entries) e.key: e.value.md5};
    final String? next;
    try {
      next = await _applyChangePages(token);
    } on drive.DetailedApiRequestError catch (e) {
      if (e.status == 410) return _fullListing(); // el token venció: se vuelve a listar todo
      rethrow;
    }
    return _deltaResult(before, next ?? token);
  });

  /// Listado completo: el token se pide ANTES de listar (lo que cambie en el medio llega en el próximo delta).
  Future<RemoteChanges> _fullListing() async {
    final start = (await _api.changes.getStartPageToken()).startPageToken!;
    await _loadAll();
    _listed = true;
    return RemoteChanges(
      files: [for (final e in _snapshot().entries) _rf(e.key, e.value)],
      nextToken: start,
      full: true,
    );
  }

  /// Pide las páginas de cambios desde [token] y las aplica a [_nodes]. Devuelve el token para la próxima vez.
  Future<String?> _applyChangePages(String token) async {
    var page = token;
    while (true) {
      final r = await _api.changes.list(
        page,
        includeRemoved: true,
        pageSize: 1000,
        spaces: 'drive',
        $fields: 'nextPageToken,newStartPageToken,changes(fileId,removed,file($_fields,trashed))',
      );
      for (final c in r.changes ?? <drive.Change>[]) {
        _applyChange(c);
      }
      if (r.nextPageToken == null) return r.newStartPageToken;
      page = r.nextPageToken!;
    }
  }

  /// Un cambio de Drive: un archivo borrado o en la papelera sale del mapa; el resto se anota.
  void _applyChange(drive.Change c) {
    final id = c.fileId;
    if (id == null) return;
    final f = c.file;
    if (c.removed == true || f == null || f.trashed == true) {
      _nodes.remove(id);
    } else {
      _nodes[id] = _Node.from(f);
    }
  }

  /// Lo que cambió respecto de [before] (ruta → md5 de antes de aplicar las páginas).
  RemoteChanges _deltaResult(Map<String, String?> before, String nextToken) {
    final hadRoot = _rootId != null;
    _pickRoot();
    if (hadRoot && _rootId == null) {
      // borraron la carpeta Vynote entera: se avisa como listado completo (y vacío), no como cientos de borrados
      return RemoteChanges(files: const [], nextToken: nextToken, full: true);
    }
    final after = _snapshot();
    return RemoteChanges(
      files: [
        for (final e in after.entries)
          if (before[e.key] != e.value.md5) _rf(e.key, e.value),
      ],
      removed: [
        for (final p in before.keys)
          if (!after.containsKey(p)) p,
      ],
      nextToken: nextToken,
    );
  }

  @override
  Future<Uint8List> download(String path) => _g(() async {
    await _ensureLoaded();
    final n = _snapshot()[path];
    if (n == null) throw const RemoteNotFoundException();
    final media = await _api.files.get(n.id, downloadOptions: drive.DownloadOptions.fullMedia) as drive.Media;
    final b = BytesBuilder(copy: false);
    await for (final chunk in media.stream) {
      b.add(chunk);
    }
    return b.takeBytes();
  });

  @override
  Future<RemoteFile> upload(String path, Uint8List bytes, {String? ifRemoteMd5}) => _g(() async {
    await _ensureLoaded();
    final existing = _snapshot()[path];
    if (existing != null) {
      // Drive no tiene escritura condicional: se mira el hash de ahora justo antes de escribir (queda una ventana
      // chica; si dos dispositivos pisan a la vez, el próximo listado lo muestra y se resuelve como conflicto)
      final cur = await _api.files.get(existing.id, $fields: 'md5Checksum,trashed') as drive.File;
      if (cur.trashed == true || cur.md5Checksum != ifRemoteMd5) throw const RemoteConflictException();
    } else if (ifRemoteMd5 != null) {
      throw const RemoteConflictException();
    }
    final media = drive.Media(Stream.value(bytes), bytes.length);
    final opts = bytes.length > kResumableFrom
        ? drive.ResumableUploadOptions(chunkSize: kUploadChunk)
        : drive.UploadOptions.defaultOptions;
    final drive.File res;
    if (existing != null) {
      res = await _api.files.update(
        drive.File(),
        existing.id,
        uploadMedia: media,
        uploadOptions: opts,
        $fields: _fields,
      );
    } else {
      final slash = path.lastIndexOf('/');
      final parent = await _ensureFolders(slash < 0 ? '' : path.substring(0, slash));
      res = await _api.files.create(
        drive.File(name: path.substring(slash + 1), parents: [parent], mimeType: 'application/octet-stream'),
        uploadMedia: media,
        uploadOptions: opts,
        $fields: _fields,
      );
    }
    final node = _Node.from(res);
    _nodes[node.id] = node;
    final got = node.md5 ?? md5.convert(bytes).toString();
    return RemoteFile(path, got, node.modified);
  });

  @override
  Future<void> delete(String path) => _g(() async {
    await _ensureLoaded();
    final n = _snapshot()[path];
    if (n == null) return;
    // a la papelera (no borrado definitivo): se puede recuperar desde Drive
    await _api.files.update(drive.File(trashed: true), n.id, $fields: 'id');
    _nodes.remove(n.id);
  });

  @override
  Future<void> purge(String path) => _g(() async {
    await _ensureLoaded();
    final n = _snapshot()[path];
    if (n == null) return;
    // borrado definitivo (no pasa por la papelera): con el cifrado no debe quedar el archivo viejo en claro
    await _api.files.delete(n.id);
    _nodes.remove(n.id);
  });

  @override
  Future<void> createFolder(String path) => _g(() async {
    await _ensureLoaded();
    await _ensureFolders(path);
  });

  /// Crea (si faltan) la raíz y las carpetas de [path] ("a/b/c"; vacío = la raíz) y devuelve el id de la última.
  Future<String> _ensureFolders(String path) async {
    var cur = _rootId;
    if (cur == null) {
      final f = await _api.files.create(
        drive.File(name: rootName, mimeType: _folderMime),
        $fields: _fields,
      );
      final n = _Node.from(f);
      _nodes[n.id] = n;
      cur = _rootId = n.id;
    }
    for (final seg in path.split('/').where((s) => s.isNotEmpty)) {
      final parent = cur!;
      _Node? hit;
      for (final n in _nodes.values) {
        if (n.folder && n.name == seg && n.parent == parent) {
          if (hit == null || n.created < hit.created) hit = n;
        }
      }
      if (hit == null) {
        final f = await _api.files.create(
          drive.File(name: seg, mimeType: _folderMime, parents: [parent]),
          $fields: _fields,
        );
        hit = _Node.from(f);
        _nodes[hit.id] = hit;
      }
      cur = hit.id;
    }
    return cur!;
  }
}
