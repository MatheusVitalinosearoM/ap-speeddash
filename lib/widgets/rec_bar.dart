import 'package:flutter/material.dart';

import '../nav.dart';
import '../screens/logs_screen.dart';
import '../services/dash_link.dart';
import '../services/data_logger.dart';
import '../theme.dart';
import 'common.dart';

/// Floating REC button pinned to the bottom-right corner of the Dashboard tab only
/// (not shown on the HUD or Settings tabs). While recording, a pill with the timer
/// and the number of samples appears next to it; tapping the pill opens Registros.
class RecFab extends StatelessWidget {
  const RecFab({super.key});

  @override
  Widget build(BuildContext context) {
    final logger = DataLogger.instance;
    return ListenableBuilder(
      listenable: logger,
      builder: (context, _) {
        final rec = logger.isRecording;
        return Row(mainAxisSize: MainAxisSize.min, children: [
          if (rec)
            GestureDetector(
              onTap: () => currentTab.value = tabRegistros,
              child: Container(
                margin: const EdgeInsets.only(right: 10),
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 10),
                decoration: BoxDecoration(
                  color: SD.surface,
                  borderRadius: BorderRadius.circular(24),
                  border: Border.all(color: SD.red.withValues(alpha: 0.7), width: 1.5),
                  boxShadow: const [BoxShadow(color: Colors.black54, blurRadius: 10)],
                ),
                child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.end, children: [
                  Text(formatClock(logger.elapsedS),
                      style: const TextStyle(
                          color: SD.red,
                          fontWeight: FontWeight.w800,
                          fontSize: 16,
                          fontFeatures: [FontFeature.tabularFigures()])),
                  Text('${logger.currentSamples} amostras',
                      style: const TextStyle(color: SD.textFaint, fontSize: 11)),
                ]),
              ),
            ),
          DecoratedBox(
            decoration: const BoxDecoration(
              shape: BoxShape.circle,
              color: SD.bg,
              boxShadow: [BoxShadow(color: Colors.black54, blurRadius: 12)],
            ),
            child: _RecButton(recording: rec, onTap: () => RecBar._toggle(context)),
          ),
        ]);
      },
    );
  }
}

/// REC control as a card (kept for reuse; the Dashboard uses [RecFab]).
class RecBar extends StatelessWidget {
  const RecBar({super.key});

  @override
  Widget build(BuildContext context) {
    final logger = DataLogger.instance;
    return ListenableBuilder(
      listenable: logger,
      builder: (context, _) {
        final rec = logger.isRecording;
        final live = logger.liveStats;
        return Container(
          padding: const EdgeInsets.fromLTRB(14, 14, 10, 14),
          decoration: BoxDecoration(
            color: SD.surface,
            borderRadius: BorderRadius.circular(SD.radius),
            border: Border.all(color: rec ? SD.red.withValues(alpha: 0.6) : Colors.transparent, width: 1.5),
          ),
          child: Row(children: [
            _RecButton(recording: rec, onTap: () => RecBar._toggle(context)),
            const SizedBox(width: 14),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(
                  rec ? formatClock(logger.elapsedS) : 'Gravar estatísticas',
                  style: TextStyle(
                    color: rec ? SD.red : SD.text,
                    fontWeight: FontWeight.w800,
                    fontSize: rec ? 22 : 16,
                    fontFeatures: const [FontFeature.tabularFigures()],
                  ),
                ),
                const SizedBox(height: 2),
                Text(
                  rec
                      ? '${logger.currentSamples} amostras · máx ${live.rpmMax} rpm · ${live.tempMax.toStringAsFixed(1)} °C'
                      : 'Registro segundo a segundo de RPM, TPS e temperatura',
                  maxLines: 2,
                  style: const TextStyle(color: SD.textFaint, fontSize: 12.5),
                ),
              ]),
            ),
            IconButton(
              tooltip: 'Registros',
              onPressed: () => currentTab.value = tabRegistros, // opens the Registros tab
              icon: Badge(
                isLabelVisible: logger.sessions.isNotEmpty,
                label: Text('${logger.sessions.length}'),
                backgroundColor: SD.accentDim,
                textColor: SD.accent,
                child: const Icon(Icons.folder_open, color: SD.textDim, size: 28),
              ),
            ),
          ]),
        );
      },
    );
  }

  static Future<void> _toggle(BuildContext context) async {
    final logger = DataLogger.instance;
    if (!logger.isRecording) {
      if (!DashLink.instance.isConnected) {
        showSnack(context, 'Conecte a Dash para gravar');
        return;
      }
      await logger.start();
      if (context.mounted) showSnack(context, 'Gravando… um registro por segundo');
      return;
    }
    final saved = await logger.stop();
    if (!context.mounted) return;
    if (saved == null) {
      showSnack(context, 'Nada gravado: sem dados ao vivo da Dash');
    } else {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(SnackBar(
          content: Text('Salvo: ${saved.name} (${formatDuration(saved.stats.durationS)})'),
          action: SnackBarAction(
            label: 'ABRIR',
            onPressed: () => Navigator.push(
              context,
              MaterialPageRoute(builder: (_) => LogDetailScreen(session: saved)),
            ),
          ),
        ));
    }
  }
}

class _RecButton extends StatefulWidget {
  final bool recording;
  final VoidCallback onTap;
  const _RecButton({required this.recording, required this.onTap});

  @override
  State<_RecButton> createState() => _RecButtonState();
}

class _RecButtonState extends State<_RecButton> with SingleTickerProviderStateMixin {
  // Created eagerly in initState: a lazy field would be first built inside dispose()
  // (when the button was never in recording state), which is not allowed.
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(vsync: this, duration: const Duration(milliseconds: 900));
    if (widget.recording) _pulse.repeat(reverse: true);
  }

  @override
  void didUpdateWidget(_RecButton old) {
    super.didUpdateWidget(old);
    if (widget.recording && !_pulse.isAnimating) _pulse.repeat(reverse: true);
    if (!widget.recording && _pulse.isAnimating) _pulse.stop();
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return GestureDetector(
      onTap: widget.onTap,
      child: Container(
        width: 64,
        height: 64,
        decoration: BoxDecoration(shape: BoxShape.circle, border: Border.all(color: SD.textDim, width: 3)),
        alignment: Alignment.center,
        child: widget.recording
            ? FadeTransition(
                opacity: Tween(begin: 0.45, end: 1.0).animate(_pulse),
                child: Container(
                  width: 24,
                  height: 24,
                  decoration: BoxDecoration(color: SD.red, borderRadius: BorderRadius.circular(5)),
                ),
              )
            : Container(
                width: 46,
                height: 46,
                decoration: const BoxDecoration(color: SD.red, shape: BoxShape.circle),
                alignment: Alignment.center,
                child: const Text('REC',
                    style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 12, letterSpacing: 1)),
              ),
      ),
    );
  }
}
