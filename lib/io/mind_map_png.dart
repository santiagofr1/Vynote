import 'dart:typed_data';
import 'dart:ui' as ui;

import 'package:flutter/painting.dart';

import '../core/domain/mind_map.dart';
import '../rendering/mind_map_painter.dart';
import 'export_raster.dart';

/// El mapa de [root] como PNG: fondo blanco, margen alrededor y nitidez según [pixelRatio] (con tope de [maxSide] px).
Future<Uint8List> renderMindMapPng(
  MindNode root, {
  double pixelRatio = 3,
  String? fontFamily,
  int maxSide = 8000,
}) async {
  final map = layoutMindMapForPaint(root, fontFamily: fontFamily);
  final r = mindMapRaster(map.bounds, pixelRatio, maxSide: maxSide);
  final rec = ui.PictureRecorder();
  final c = ui.Canvas(rec);
  c.scale(r.ratio);
  c.drawRect(ui.Rect.fromLTWH(0, 0, r.w / r.ratio + 1, r.h / r.ratio + 1), Paint()..color = const Color(0xFFFFFFFF));
  c.translate(mindMapMargin - map.bounds.left, mindMapMargin - map.bounds.top);
  paintMindMap(c, map, fontFamily: fontFamily);
  return opaquePng(await rasterizeStable(rec.endRecording(), r.w, r.h), r.w, r.h);
}
