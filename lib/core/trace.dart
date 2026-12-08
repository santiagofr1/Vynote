import 'dart:developer' as developer;

import 'package:flutter/foundation.dart';

/// Corre [f] marcando un tramo en la línea de tiempo (DevTools / `tool/traza.sh`, que miran los eventos `ON …`).
/// Solo en modo profile: en debug y en release es llamar a [f] directamente, sin costo.
T trace<T>(String name, T Function() f) => kProfileMode ? developer.Timeline.timeSync(name, f) : f();
