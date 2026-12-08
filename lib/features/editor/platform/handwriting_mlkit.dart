import 'dart:io' show Platform;

import 'package:google_mlkit_digital_ink_recognition/google_mlkit_digital_ink_recognition.dart' as ml;

import '../../../core/domain/domain.dart';
import '../../../core/log.dart';
import 'handwriting.dart';
import 'ink_model_tag.dart';

/// Reconocimiento de letra de ML Kit (en el dispositivo). El idioma se elige con [tag] (ver los modelos en
/// developers.google.com/ml-kit/vision/digital-ink-recognition/base-models).
class MlKitHandwriting implements HandwritingRecognizer {
  @override
  String tag = 'es';
  static const _timeout = Duration(seconds: 25);
  final _models = ml.DigitalInkRecognizerModelManager();
  final _download = SingleFlight<bool>();

  @override
  Future<void> deleteUnusedModels(String keepTag) async {
    for (final e in kInkRegions.entries) {
      for (final t in [e.key, for (final r in e.value) '${e.key}-$r']) {
        if (t == keepTag) continue;
        try {
          if (await _models.isModelDownloaded(t)) await _models.deleteModel(t);
        } catch (e) {
          Log.w('letra', 'no se pudo borrar el modelo $t', e);
        }
      }
    }
  }

  @override
  Future<bool> isModelReady() async {
    try {
      return await _models.isModelDownloaded(tag);
    } catch (e, st) {
      Log.w('letra', 'no se pudo consultar el modelo', e, st);
      return false;
    }
  }

  @override
  Future<bool> ensureModel() => _download.run(() async {
    try {
      if (await _models.isModelDownloaded(tag)) return true;
      final ok = await _models.downloadModel(tag, isWifiRequired: false);
      if (!ok) Log.w('letra', 'no se pudo bajar el modelo $tag');
      return ok;
    } catch (e) {
      Log.w('letra', 'error al bajar el modelo', e);
      return false;
    }
  });

  /// Tope para leer (con la bajada del modelo incluida); si vence, devuelve null y la bajada sigue en segundo plano.
  @override
  Future<String?> recognize(List<Stroke> strokes) => _read(strokes).timeout(
    _timeout,
    onTimeout: () {
      Log.w('letra', 'venció el tiempo (${_timeout.inSeconds} s) leyendo; la bajada sigue en segundo plano');
      return null;
    },
  );

  Future<String?> _read(List<Stroke> strokes) async {
    ml.DigitalInkRecognizer? rec;
    try {
      if (!await ensureModel()) return null;
      // en el orden en que se escribieron, con tiempos inventados: 10 ms entre puntos y 300 ms entre trazos
      final ordered = List.of(strokes)..sort((a, b) => a.z.compareTo(b.z));
      final ink = ml.Ink();
      var t = 0;
      for (final s in ordered) {
        final st = ml.Stroke();
        for (var i = 0; i + 1 < s.pts.length; i += 3) {
          st.points.add(ml.StrokePoint(x: s.pts[i], y: s.pts[i + 1], t: t));
          t += 10;
        }
        t += 300;
        ink.strokes.add(st);
      }
      rec = ml.DigitalInkRecognizer(languageCode: tag);
      final out = await rec.recognize(ink);
      final text = out.isEmpty ? '' : out.first.text.trim();
      if (text.isEmpty) Log.i('letra', 'sin candidatos (${ink.strokes.length} trazos)');
      return text.isEmpty ? null : text;
    } catch (e, st) {
      Log.e('letra', 'error al reconocer', e, st);
      return null;
    } finally {
      try {
        await rec?.close();
      } catch (_) {
        // ya estaba cerrado
      }
    }
  }
}

/// El reconocedor de esta plataforma (null donde no hay). En la variante de F-Droid este archivo se reemplaza por un stub.
HandwritingRecognizer? platformHandwriting() => Platform.isAndroid ? MlKitHandwriting() : null;
