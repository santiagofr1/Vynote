import 'dart:io';
import 'dart:typed_data';

import 'domain.dart';

/// Interfaces chicas con lo que la UI necesita de [Storage] (la implementa él): así los widgets no dependen de todo el
/// almacenamiento.

/// Dónde están los archivos de media (imágenes y audios) de los cuadernos.
abstract interface class MediaFiles {
  File media(String name);
}

/// Dónde se guardan las preferencias (se mezclan con las que ya hay).
abstract interface class PrefsSink {
  Future<void> savePrefs(Map<String, dynamic> p);
}

/// Lo que el editor de páginas necesita de [Storage]: media y carga/descarga perezosa de hojas.
abstract interface class SheetStore implements MediaFiles {
  /// Guarda [bytes] como un archivo nuevo de media con extensión [ext]; devuelve su nombre.
  Future<String> addMedia(List<int> bytes, String ext);

  /// Carga las hojas [ids] que no estén cargadas y las pone en [doc]; devuelve los ids que cargó.
  /// [meshFirst]: si se da, solo las mallas de esas hojas llegan con la hoja; las demás se arman después.
  Future<List<String>> loadSheets(NotebookDoc doc, Iterable<String> ids, {Set<String>? meshFirst});

  /// Suelta de memoria las hojas [ids] que se pueden soltar sin perder nada ([canUnload] además de las reglas propias).
  /// Devuelve las que soltó y las que había que marcar sucias para que se guarden ([healed]).
  Future<({List<String> unloaded, List<String> healed})> unloadSheets(
    NotebookDoc doc,
    Iterable<String> ids, {
    bool Function(String id)? canUnload,
  });

  /// El contenido de la hoja [m] leído de disco, sin tocar ningún documento (vacío si falta o está rota).
  Future<SheetContent> readSheetContent(Notebook nb, SheetMeta m);
}

/// Lo que el cuaderno abierto, la exportación y la importación de media necesitan de [Storage].
abstract interface class NotebookStore implements SheetStore, PrefsSink {
  /// Si se codifica y decodifica en otro isolate (los tests de widgets lo apagan).
  bool get isolates;

  /// Carpeta raíz de los datos (plantillas y demás archivos propios).
  Directory get dir;

  /// Las preferencias guardadas, incluidas las de esta sesión que todavía no llegaron a disco.
  Future<Map?> loadPrefsSettled();

  /// Guarda [src] como un archivo nuevo de media con extensión [ext]; devuelve su nombre.
  Future<String> addMediaFile(File src, String ext);

  /// El archivo de la hoja [sheetId] del cuaderno [nbId].
  File sheetFile(String nbId, String sheetId);

  /// Abre el cuaderno [nb] cargando solo las hojas cercanas a [around] (a [radius] de distancia).
  Future<NotebookDoc> openNotebook(Notebook nb, {int around = 0, int radius = 2, bool meshAll = false});

  /// Abre la sección [id] de [nb].
  Future<NotebookDoc> openSection(Notebook nb, String id);

  /// Una sola hoja de [nb] (índice 0 en el documento que vuelve), sin tocar el resto del cuaderno.
  Future<NotebookDoc?> loadSheetDoc(Notebook nb, int index);

  /// Guarda el cuaderno [doc]: solo escribe lo que cambió.
  Future<void> saveNotebook(NotebookDoc doc);

  /// Espera a que termine el guardado en curso de [nbId].
  Future<void> settle(String nbId);

  /// Hay un guardado de [nbId] en curso.
  bool isSaving(String nbId);

  /// En memoria hay datos del cuaderno que todavía no están en su notebook.json.
  bool hasUnsavedMeta(NotebookDoc doc);

  /// Los textos y notas de la hoja [m] leídos de disco, sin abrir el cuaderno.
  Future<List<SheetText>> readSheetTexts(Notebook nb, SheetMeta m);

  /// Escribe el archivo de una hoja que [nb] todavía no tiene; false si ya la tiene o el archivo ya existe.
  Future<bool> writeNewSheetLive(Notebook nb, String sheetId, Uint8List bytes);

  /// Reemplaza el contenido de la hoja [sheetId] de [doc] por [bytes] si el disco sigue teniendo el md5 [expectDiskMd5];
  /// false = no se pudo, no se tocó nada.
  Future<bool> replaceSheetLive(
    NotebookDoc doc,
    String sheetId,
    Uint8List bytes,
    String expectDiskMd5, {
    bool Function(String id)? canUnload,
  });

  /// Borra el archivo de una hoja que [nb] ya no tiene; false si la sigue teniendo o el disco no es lo esperado.
  Future<bool> deleteSheetLive(Notebook nb, String sheetId, String expectDiskMd5);

  /// Escribe tal cual el notebook.json que llegó de la nube y deja anotado que lo que hay en memoria es lo guardado.
  Future<void> adoptNotebookJsonLive(NotebookDoc doc, Uint8List bytes);

  /// El md5 del notebook.json de [nbId] en disco (null si no existe), sincrónico.
  String? notebookJsonMd5Sync(String nbId);

  /// Borra el cuaderno [nb] y sus archivos.
  Future<void> deleteNotebook(NotesIndex idx, Notebook nb);

  /// Manda el cuaderno [nb] a la papelera (ver kTrashDays).
  Future<void> trashNotebook(NotesIndex idx, Notebook nb);

  /// Guarda el índice de cuadernos.
  Future<void> saveIndex(NotesIndex idx);

  /// Escribe [rel] (ruta relativa a [dir]) de forma atómica.
  Future<void> writeSyncFile(String rel, List<int> bytes);

  /// Borra [rel] (ruta relativa a [dir]).
  Future<void> deleteSyncFile(String rel);
}

/// Un texto o nota de una hoja leída de disco (ver `Storage.readSheetTexts`).
typedef SheetText = ({String id, double y, String text, bool sticky});
