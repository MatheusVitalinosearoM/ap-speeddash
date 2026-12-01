import 'package:flutter/material.dart';

import '../services/dash_link.dart';
import '../services/data_logger.dart';
import 'ap_logo.dart';
import '../theme.dart';

/// App logo: speedometer mark + wordmark.
class SpeedDashLogo extends StatelessWidget {
  final bool compact;
  const SpeedDashLogo({super.key, this.compact = false});

  @override
  Widget build(BuildContext context) {
    final mark = Container(
      width: 44,
      height: 44,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(color: SD.accent, width: 3),
      ),
      child: Icon(Icons.speed_rounded, color: SD.accent, size: 26),
    );
    if (compact) return mark;
    return Row(mainAxisSize: MainAxisSize.min, children: [
      mark,
      const SizedBox(width: 10),
      Text.rich(TextSpan(children: [
        TextSpan(text: 'AP ', style: TextStyle(fontWeight: FontWeight.w800, color: SD.accent)),
        TextSpan(
            text: 'Speed',
            style: TextStyle(fontFamily: 'Chakra Petch', fontWeight: FontWeight.w500, fontStyle: FontStyle.italic)),
        TextSpan(
            text: 'Dash',
            style: TextStyle(fontFamily: 'Chakra Petch', fontWeight: FontWeight.w700, fontStyle: FontStyle.italic)),
      ]), style: TextStyle(fontSize: 22, color: SD.text, letterSpacing: 0.5)),
    ]);
  }
}

/// Pill-shaped status indicator used in the header.
class StatusChip extends StatelessWidget {
  final IconData icon;
  final String label;
  final Color dot;
  final bool filledDot;
  const StatusChip({
    super.key,
    required this.icon,
    required this.label,
    required this.dot,
    this.filledDot = true,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
      decoration: BoxDecoration(
        color: SD.surface,
        borderRadius: BorderRadius.circular(12),
      ),
      child: Row(mainAxisSize: MainAxisSize.min, children: [
        Icon(icon, size: 16, color: SD.textDim),
        const SizedBox(width: 8),
        Container(
          width: 9,
          height: 9,
          decoration: BoxDecoration(
            shape: BoxShape.circle,
            color: filledDot ? dot : Colors.transparent,
            border: Border.all(color: dot, width: 1.6),
          ),
        ),
        const SizedBox(width: 6),
        Text(label,
            style: const TextStyle(
                color: SD.textDim, fontWeight: FontWeight.w700, fontSize: 12, letterSpacing: 0.6)),
      ]),
    );
  }
}

/// Header row shared by the main tabs: logo + Bluetooth and data chips.
class DashHeader extends StatelessWidget {
  final DashLink link;

  /// Show the red "REC" badge while recording (Dashboard tab only).
  final bool showRec;
  const DashHeader({super.key, required this.link, this.showRec = false});

  @override
  Widget build(BuildContext context) {
    final (btLabel, btColor, btFilled) = switch (link.state) {
      LinkState.connected => ('CONECTADO', SD.green, true),
      LinkState.connecting => ('CONECTANDO', SD.yellow, true),
      LinkState.error => ('ERRO', SD.red, true),
      LinkState.idle => ('STAND-BY', SD.textFaint, true),
    };
    final live = link.isLive;
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 12),
      child: Row(children: [
        const ApLogo(height: 30),
        const SizedBox(width: 8),
        ListenableBuilder(
          listenable: DataLogger.instance,
          builder: (_, _) => showRec && DataLogger.instance.isRecording
              ? Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
                  decoration: BoxDecoration(color: SD.red, borderRadius: BorderRadius.circular(6)),
                  child: const Text('REC',
                      style: TextStyle(color: Colors.white, fontWeight: FontWeight.w900, fontSize: 11)),
                )
              : const SizedBox.shrink(),
        ),
        const SizedBox(width: 8),
        // chips shrink to fit on narrow phones instead of overflowing
        Expanded(
          child: FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerRight,
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              StatusChip(icon: Icons.bluetooth, label: btLabel, dot: btColor, filledDot: btFilled),
              const SizedBox(width: 8),
              StatusChip(
                icon: Icons.sync,
                label: live ? 'AO VIVO' : 'INATIVO',
                dot: live ? SD.accent : SD.textFaint,
                filledDot: live,
              ),
            ]),
          ),
        ),
      ]),
    );
  }
}

/// Rounded dark card with optional title.
class SectionCard extends StatelessWidget {
  final String? title;
  final Widget child;
  final EdgeInsets padding;
  const SectionCard({super.key, this.title, required this.child, this.padding = const EdgeInsets.all(18)});

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      decoration: BoxDecoration(color: SD.surface, borderRadius: BorderRadius.circular(SD.radius)),
      padding: padding,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (title != null) ...[
          Text(title!,
              style: const TextStyle(color: SD.textDim, fontSize: 13, fontWeight: FontWeight.w700, letterSpacing: 0.8)),
          const SizedBox(height: 14),
        ],
        child,
      ]),
    );
  }
}

void showSnack(BuildContext context, String msg) {
  ScaffoldMessenger.of(context)
    ..hideCurrentSnackBar()
    ..showSnackBar(SnackBar(content: Text(msg)));
}
