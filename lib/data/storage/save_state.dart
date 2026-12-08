part of '../storage.dart';

/// Lo que se sabe del disco de un cuaderno y la cola de guardado.
class _DiskState {
  final Map<String, String> hashes; // id de hoja → hash de su archivo (solo las hojas cuyo archivo se leyó o escribió)
  final digests = <String, String>{}; // id de hoja → huella de su contenido en disco (ver [sheetDigest])
  String meta; // notebook.json como está escrito
  Set<String> onDisk; // ids de las hojas que figuran en el notebook.json de disco (aunque no estén cargadas)
  _DiskState(this.hashes, this.meta, this.onDisk);
}

class _SaveQueue {
  Future<void>? running;
  NotebookDoc? waiting; // pedido mientras se guardaba
  Completer<void>? waiters;
}
