// The phone's own (free) speech recogniser. No popup: the microphone just turns on (web lib/price-compare/voice.ts nativeListen).
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import 'lucide.dart';
import '../core/i18n.dart';
import '../core/theme.dart';
import 'widgets.dart';

const _speech = MethodChannel('shriah/speech');

/// What was heard, best guess first. Empty when nothing was heard.
Future<List<String>> listenOnce({void Function(double level)? onLevel, void Function(String text)? onPartial}) async {
  if (!await Permission.microphone.request().isGranted) throw PlatformException(code: 'PERMISSION', message: 'Microphone permission denied');
  _speech.setMethodCallHandler((c) async {
    if (c.method == 'level') onLevel?.call((c.arguments as num).toDouble());
    if (c.method == 'partial') onPartial?.call('${c.arguments}');
  });
  final r = await _speech.invokeListMethod<String>('listen') ?? const <String>[];
  return [
    for (final s in r)
      if (s.trim().isNotEmpty) s.trim()
  ];
}

/// Microphone button: tap to speak, tap again to finish. Red and growing with the voice while it listens.
class MicButton extends StatefulWidget {
  final void Function(List<String> heard) onHeard;
  final void Function(String text)? onPartial;
  final void Function(bool on)? onListening;
  const MicButton({super.key, required this.onHeard, this.onPartial, this.onListening});
  @override
  State<MicButton> createState() => _MicButtonState();
}

class _MicButtonState extends State<MicButton> {
  bool on = false;
  double level = 0;

  @override
  void dispose() {
    if (on) _speech.invokeMethod<void>('stop').ignore();
    super.dispose();
  }

  Future<void> _tap() async {
    if (on) return _speech.invokeMethod<void>('stop').ignore();
    setState(() => on = true);
    widget.onListening?.call(true);
    try {
      final heard = await listenOnce(
          onLevel: (v) => safeSet(() => level = v),
          onPartial: (t) {
            if (mounted) widget.onPartial?.call(t);
          });
      if (!mounted) return;
      heard.isEmpty ? toast("Didn't hear anything — try again") : widget.onHeard(heard);
    } on MissingPluginException {
      toast('Speech recognition is not available on this phone', error: true);
    } on PlatformException catch (e) {
      toast(e.message ?? 'Voice search failed', error: true);
    } finally {
      safeSet(() {
        on = false;
        level = 0;
      });
      if (mounted) widget.onListening?.call(false);
    }
  }

  @override
  Widget build(BuildContext context) => IconButton(
        tooltip: tr('Voice search'),
        style: on ? IconButton.styleFrom(backgroundColor: AppColors.danger, foregroundColor: Colors.white) : null,
        icon: Transform.scale(scale: 1 + level * .5, child: const Icon(Lucide.mic, size: 21)),
        onPressed: _tap,
      );
}
