/// Tiempos y medidas que se repiten en varios archivos de la app.
library;

import 'package:flutter/foundation.dart';

/// Transición corta de un control (resaltado, cambio de color o de tamaño).
const kFastAnim = Duration(milliseconds: 120);

/// Transición de una tarjeta o de un botón de la barra (un poco más lenta que [kFastAnim]).
const kShortAnim = Duration(milliseconds: 160);

/// Animación del scroll del editor hacia un destino (un título, un elemento, una hoja).
const kScrollToAnim = Duration(milliseconds: 380);

/// Un cuadro a ~60 fps: para los timers que hacen una tarea por cuadro (auto-scroll al arrastrar, precarga).
const kFrame = Duration(milliseconds: 16);

/// Un latido del punto que pulsa (grabando, cambios remotos).
const kPulse = Duration(milliseconds: 900);

/// Cuánto hay que dejar apretado un botón para que aparezca su tooltip.
const kTooltipWait = Duration(milliseconds: 600);

/// Sin tocar el scroll durante este tiempo, el editor lo considera quieto y vuelve a pintar lo pesado.
const kScrollIdle = Duration(milliseconds: 120);

/// Alto de una fila de ícono del menú ⋮ del cuaderno (también el mínimo táctil cómodo).
const kMenuIconRowHeight = 56.0;

/// Interfaz de escritorio (menú, cinta de herramientas, panel lateral a la derecha). La tablet y los tests que la
/// simulan (plataforma android) quedan con la interfaz táctil de siempre.
bool get desktopUi => switch (defaultTargetPlatform) {
  TargetPlatform.linux || TargetPlatform.windows || TargetPlatform.macOS => true,
  _ => false,
};
