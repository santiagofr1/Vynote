import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/gestures.dart';
import 'package:flutter/services.dart';
import 'package:material_symbols_icons/symbols.dart';
import 'package:material_ui/material_ui.dart';

import '../../../core/domain/domain.dart';
import '../../../core/theme/metrics.dart';
import '../../../l10n/l10n.dart';
import '../../../l10n/language_settings.dart';
import '../../../platform/voice_recorder.dart';
import '../spell/spell_bubble.dart';
import '../spell/spell_menu.dart';
import '../spell/spell_service.dart';
import 'pdf_page_image.dart';

const _stickyInk = Color(0xFF2B2A27);

/// Elemento insertado en la hoja (imagen, página de PDF, nota adhesiva, audio o zona de link), en su lugar y tamaño.
class ItemView extends StatelessWidget {
  final Item item;
  final File file; // imagen o audio en media/ (puede no existir)
  final double scale;
  final bool textMode, selected;
  final ValueChanged<String> onStickyChanged;
  final ValueChanged<bool>? onStickyFocus; // la nota ganó o perdió el foco (el editor la deja armada mientras lo tenga)

  /// Esc escribiendo en la nota: el editor la suelta y la deja seleccionada (así se borra con Supr, #62).
  final VoidCallback? onStickyEscape;

  /// La nota toma el teclado en cuanto se arma o se pide (recién insertada, o clic en una nota ya elegida, #63).
  final bool stickyAutofocus;

  /// La grabación de voz en curso (un audio que se está grabando se dibuja como etiqueta "Grabando") y qué hacer al tocar parar.
  final VoiceRecorder? recorder;
  final VoidCallback? onStopRecording;
  const ItemView({
    super.key,
    required this.item,
    required this.file,
    required this.scale,
    required this.textMode,
    required this.selected,
    required this.onStickyChanged,
    this.onStickyFocus,
    this.onStickyEscape,
    this.stickyAutofocus = false,
    this.recorder,
    this.onStopRecording,
  });

  @override
  Widget build(BuildContext context) {
    final it = item, s = scale;
    final cs = Theme.of(context).colorScheme;
    final Widget child = switch (it.type) {
      'image' => ClipRRect(
        borderRadius: BorderRadius.circular(4 * s),
        child: Image.file(
          file,
          fit: BoxFit.fill,
          gaplessPlayback: true,
          errorBuilder: (_, _, _) => Container(color: const Color(0xFFE6E3DA)),
        ),
      ),
      'pdf' => ClipRRect(
        borderRadius: BorderRadius.circular(4 * s),
        child: PdfPageImage(file: file, page: it.page, logicalWidth: it.w * s),
      ),
      'sticky' => Container(
        decoration: BoxDecoration(
          color: parseColor(it.color),
          borderRadius: BorderRadius.circular(10 * s),
          boxShadow: const [BoxShadow(color: Color(0x22000000), blurRadius: 8, offset: Offset(0, 3))],
        ),
        child: Stack(
          children: [
            Padding(
              padding: EdgeInsets.fromLTRB(16 * s, kStickyGrip * s, 16 * s, 10 * s),
              child: IgnorePointer(
                // se escribe solo en modo texto; si no, el lápiz dibuja encima
                ignoring: !textMode,
                child: StickyField(
                  key: ValueKey('sticky-${it.id}'),
                  text: it.text,
                  fontSize: 20 * s,
                  onChanged: onStickyChanged,
                  onFocus: onStickyFocus,
                  onEscape: onStickyEscape,
                  autofocus: stickyAutofocus,
                ),
              ),
            ),
            // la agarradera: el editor mueve la nota desde acá (el puntero lo recibe la hoja, no el ícono)
            Positioned(
              left: 0,
              right: 0,
              top: 0,
              height: kStickyGrip * s,
              child: MouseRegion(
                key: ValueKey('sticky-grip-${it.id}'),
                cursor: SystemMouseCursors.move,
                child: IgnorePointer(
                  child: Center(child: Icon(Icons.drag_handle, size: 18 * s, color: _stickyInk.withValues(alpha: .35))),
                ),
              ),
            ),
          ],
        ),
      ),
      'link' => IgnorePointer(
        // el toque lo maneja el editor; acá solo se marca la zona: subrayado abajo y una chapita arriba a la derecha
        child: Stack(
          key: ValueKey('link-${it.id}'),
          clipBehavior: Clip.none,
          children: const [
            Positioned(left: 0, right: 0, bottom: 0, height: 2, child: ColoredBox(color: Color(0x993B82F6))),
            Positioned(
              right: -9,
              top: -9,
              width: 18,
              height: 18,
              child: DecoratedBox(
                decoration: BoxDecoration(color: Color(0xFF3B82F6), shape: BoxShape.circle),
                child: Icon(Icons.link, size: 12, color: Colors.white),
              ),
            ),
          ],
        ),
      ),
      _ =>
        recorder == null
            ? AudioChip(file: file, dur: it.dur, scale: s, name: it.text)
            : ListenableBuilder(
                listenable: recorder!,
                builder: (_, _) => recorder!.isRecording(it.id)
                    ? RecordingChip(recorder: recorder!, scale: s, name: it.text, onStop: onStopRecording)
                    : AudioChip(file: file, dur: it.dur, scale: s, name: it.text),
              ),
    };
    return Positioned(
      left: it.x * s,
      top: it.y * s,
      width: it.w * s,
      height: it.h * s,
      child: DecoratedBox(
        position: DecorationPosition.foreground,
        decoration: BoxDecoration(
          border: selected ? Border.all(color: cs.primary.withValues(alpha: .7), width: 1.5) : null,
          borderRadius: BorderRadius.circular(6),
        ),
        child: child,
      ),
    );
  }
}

/// Campo de texto de una nota adhesiva (mantiene su propio controlador)
class StickyField extends StatefulWidget {
  final String text;
  final double fontSize;
  final ValueChanged<String> onChanged;
  final ValueChanged<bool>? onFocus;
  final VoidCallback? onEscape;
  final bool autofocus;
  const StickyField({
    super.key,
    required this.text,
    required this.fontSize,
    required this.onChanged,
    this.onFocus,
    this.onEscape,
    this.autofocus = false,
  });
  @override
  State<StickyField> createState() => _StickyFieldState();
}

class _StickyFieldState extends State<StickyField> {
  late final c = SpellTextController(text: widget.text);
  final focus = FocusNode();

  // corrector: idioma, ajuste y lista personal se leen del contexto cada vez que se chequea
  BuildContext? _ctx;
  late final spell = SpellChecker(
    engine: spellEngine,
    lang: _lang,
    enabled: () => LanguageScope.maybeOf(_ctx ?? context)?.spellCheck ?? true,
    ignore: () => LanguageScope.maybeOf(_ctx ?? context)?.spellIgnore ?? const {},
  );
  String _last = '';

  String _lang() {
    final code = Localizations.localeOf(_ctx ?? context).languageCode;
    return LanguageScope.maybeOf(_ctx ?? context)?.effectiveInk(code) ?? code;
  }

  void _onText() {
    if (c.text == _last) return;
    _last = c.text;
    spell.schedule(c.text);
  }

  @override
  void initState() {
    super.initState();
    if (widget.autofocus) _focusSoon();
    _last = c.text;
    c.addListener(_onText);
    spell.addListener(() => c.spell = spell.issues);
    // la primera pasada, ya con el contexto armado
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (mounted) spell.schedule(c.text);
    });
  }

  @override
  void didUpdateWidget(StickyField old) {
    super.didUpdateWidget(old);
    if (widget.autofocus && !old.autofocus) _focusSoon();
  }

  /// Después del cuadro: la nota recién armada ya está en el árbol; el cursor queda al final.
  void _focusSoon() => WidgetsBinding.instance.addPostFrameCallback((_) {
    if (!mounted) return;
    c.selection = TextSelection.collapsed(offset: c.text.length);
    focus.requestFocus();
  });

  @override
  void dispose() {
    spell.dispose();
    c.dispose();
    focus.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    _ctx = context;
    return _field(context);
  }

  void _replace(SpellIssue issue, String word) {
    // un cambio por código no llama a `onChanged`: se avisa a mano para que la nota se guarde
    c.value = c.value.copyWith(
      text: c.text.replaceRange(issue.start, issue.end, word),
      selection: TextSelection.collapsed(offset: issue.start + word.length),
      composing: TextRange.empty,
    );
    widget.onChanged(c.text);
  }

  void _ignore(BuildContext context, String word) {
    LanguageScope.maybeOf(context)?.addSpellIgnore(word);
    spell.schedule(c.text);
  }

  Widget _field(BuildContext context) => Focus(
    canRequestFocus: false,
    onFocusChange: widget.onFocus,
    onKeyEvent: (_, e) {
      if (e is! KeyDownEvent || e.logicalKey != LogicalKeyboardKey.escape || widget.onEscape == null) {
        return KeyEventResult.ignored;
      }
      widget.onEscape!();
      return KeyEventResult.handled;
    },
    child: SpellBubble(
      controller: c,
      focus: focus,
      issues: () => c.spell,
      lead: 0,
      issuesChanged: spell,
      onReplace: _replace,
      onIgnore: (w) => _ignore(context, w),
      child: TextField(
        controller: c,
        focusNode: focus,
        maxLines: null,
        expands: true,
        style: TextStyle(fontSize: widget.fontSize, height: 1.35, color: _stickyInk),
        // el tema general pone borde violeta al enfocar y `collapsed` no lo anula: se saca a mano (#76)
        decoration: InputDecoration.collapsed(
          hintText: context.l10n.stickyHint,
          hintStyle: const TextStyle(color: Color(0x662B2A27)),
          border: InputBorder.none,
        ).copyWith(focusedBorder: InputBorder.none, enabledBorder: InputBorder.none, filled: false),
        cursorColor: _stickyInk,
        onChanged: widget.onChanged,
        // no se usa `spellCheckConfiguration`: el subrayado lo arma [SpellTextController]
        contextMenuBuilder: (ctx, state) =>
            spellContextMenu(ctx, state, issues: c.spell, lead: 0, onReplace: _replace, onIgnore: (w) => _ignore(ctx, w)),
      ),
    ),
  );
}

/// Audio insertado: tocar para reproducir/pausar
class AudioChip extends StatefulWidget {
  final File file;
  final int dur;
  final double scale;

  /// Nombre del audio ("Audio 3"); vacío en los audios viejos, que se ven como "Audio".
  final String name;
  const AudioChip({super.key, required this.file, required this.dur, required this.scale, this.name = ''});
  @override
  State<AudioChip> createState() => _AudioChipState();
}

class _AudioChipState extends State<AudioChip> {
  AudioPlayer? player;
  bool playing = false;
  Duration pos = Duration.zero;

  @override
  void dispose() {
    player?.dispose();
    super.dispose();
  }

  Future<void> _toggle() async {
    if (player == null) {
      player = AudioPlayer();
      player!.onPositionChanged.listen((p) => mounted ? setState(() => pos = p) : null);
      player!.onPlayerComplete.listen(
        (_) => mounted
            ? setState(() {
                playing = false;
                pos = Duration.zero;
              })
            : null,
      );
    }
    if (playing) {
      await player!.pause();
    } else {
      await player!.play(DeviceFileSource(widget.file.path));
    }
    if (mounted) setState(() => playing = !playing);
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.scale;
    // Solo el botón de reproducir (los primeros ~54 unidades, ver PageEditor.kAudioPlayZone) reproduce: el resto del audio
    // es para elegirlo y moverlo con el dedo. Con el lápiz no reproduce: sigue escribiendo / eligiendo encima.
    return Container(
      decoration: BoxDecoration(color: const Color(0xFFE9E6F5), borderRadius: BorderRadius.circular(999)),
      padding: EdgeInsets.only(right: 10 * s),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            supportedDevices: const {PointerDeviceKind.touch, PointerDeviceKind.mouse},
            onTap: _toggle,
            child: Padding(
              padding: EdgeInsets.only(left: 10 * s, right: 8 * s),
              child: Center(
                child: Icon(
                  playing ? Symbols.pause_circle : Symbols.play_circle,
                  size: 34 * s,
                  fill: 1,
                  color: const Color(0xFF5B4FC4),
                ),
              ),
            ),
          ),
          Expanded(
            child: Align(
              alignment: Alignment.centerLeft,
              child: Text(
                playing || pos > Duration.zero
                    ? '${fmtDuration(pos.inMilliseconds)} / ${fmtDuration(widget.dur)}'
                    : '${widget.name.isEmpty ? context.l10n.audioPrefix : widget.name} · ${fmtDuration(widget.dur)}',
                maxLines: 1,
                overflow: TextOverflow.fade,
                style: TextStyle(
                  fontSize: 19 * s,
                  color: _stickyInk,
                  fontFeatures: const [FontFeature.tabularFigures()],
                ),
              ),
            ),
          ),
          SizedBox(width: 24 * s), // equilibra el ícono de la izquierda
        ],
      ),
    );
  }
}

/// Audio que se está grabando: "Grabando" con un punto rojo que late, el tiempo transcurrido y el botón de parar (cuadrado).
/// Es un elemento común: se elige, se mueve y se escala. Solo el botón de parar (los últimos [stopZone] de ancho) responde
/// al toque del dedo o el mouse; el resto es para elegirlo y moverlo.
class RecordingChip extends StatefulWidget {
  /// Ancho (unidades de la hoja, desde el borde derecho) de la zona del botón de parar; ver `PageEditor._fingerTap`.
  static const stopZone = 64.0;
  final VoiceRecorder recorder;
  final double scale;
  final VoidCallback? onStop;

  /// Nombre del audio que se graba; se muestra después de "Grabando".
  final String name;
  const RecordingChip({super.key, required this.recorder, required this.scale, this.name = '', this.onStop});
  @override
  State<RecordingChip> createState() => _RecordingChipState();
}

class _RecordingChipState extends State<RecordingChip> with SingleTickerProviderStateMixin {
  late final pulse = AnimationController(vsync: this, duration: kPulse)..repeat(reverse: true);

  @override
  void dispose() {
    pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.scale, red = Theme.of(context).colorScheme.error;
    return Container(
      key: const ValueKey('recordingChip'),
      decoration: BoxDecoration(
        color: const Color(0xFFF6E7E5),
        borderRadius: BorderRadius.circular(999),
        border: Border.all(color: red.withValues(alpha: .35), width: 1.5),
      ),
      padding: EdgeInsets.only(left: 18 * s, right: 10 * s),
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          FadeTransition(
            opacity: Tween(begin: .3, end: 1.0).animate(pulse),
            child: Container(
              key: const ValueKey('recordingDot'),
              width: 16 * s,
              height: 16 * s,
              decoration: BoxDecoration(color: red, shape: BoxShape.circle),
            ),
          ),
          SizedBox(width: 12 * s),
          Expanded(
            child: Text(
              '${widget.name.isEmpty ? context.l10n.notebookRecording : context.l10n.notebookRecordingNamed(widget.name)}  ${fmtDuration(widget.recorder.elapsedMs)}',
              key: const ValueKey('recordingTime'),
              maxLines: 1,
              overflow: TextOverflow.fade,
              style: TextStyle(fontSize: 19 * s, color: _stickyInk, fontFeatures: const [FontFeature.tabularFigures()]),
            ),
          ),
          GestureDetector(
            behavior: HitTestBehavior.opaque,
            supportedDevices: const {PointerDeviceKind.touch, PointerDeviceKind.mouse},
            onTap: widget.onStop,
            child: Container(
              key: const ValueKey('recordingStop'),
              width: 44 * s,
              height: 44 * s,
              decoration: BoxDecoration(color: red, shape: BoxShape.circle),
              child: Icon(Symbols.stop, size: 26 * s, fill: 1, color: Colors.white),
            ),
          ),
        ],
      ),
    );
  }
}
