import 'dart:io';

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

/// Un texto o nota de una hoja leída de disco (ver `Storage.readSheetTexts`).
typedef SheetText = ({String id, double y, String text, bool sticky});
