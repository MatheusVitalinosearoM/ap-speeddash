import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';

/// Segmented arc tachometer (240° sweep) with shift-light coloring.
class RpmGauge extends StatelessWidget {
  final int rpm;
  final int rpmMax;
  final int rpmLimit;
  const RpmGauge({super.key, required this.rpm, required this.rpmMax, required this.rpmLimit});

  @override
  Widget build(BuildContext context) {
    final shift = rpm >= rpmLimit;
    return TweenAnimationBuilder<double>(
      tween: Tween(end: rpm.toDouble()),
      duration: const Duration(milliseconds: 180),
      curve: Curves.easeOut,
      builder: (context, value, _) => AspectRatio(
        aspectRatio: 1.25,
        child: CustomPaint(
          painter: _RpmPainter(value: value, max: rpmMax.toDouble(), limit: rpmLimit.toDouble()),
          child: Center(
            child: Padding(
              padding: const EdgeInsets.only(top: 18),
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(
                  value.round().toString(),
                  style: TextStyle(
                    fontSize: 64,
                    height: 1,
                    fontWeight: FontWeight.w800,
                    fontFeatures: const [FontFeature.tabularFigures()],
                    color: shift ? SD.red : SD.text,
                  ),
                ),
                const SizedBox(height: 4),
                const Text('RPM',
                    style: TextStyle(color: SD.textDim, fontWeight: FontWeight.w700, letterSpacing: 3)),
                const SizedBox(height: 10),
                AnimatedOpacity(
                  opacity: shift ? 1 : 0,
                  duration: const Duration(milliseconds: 120),
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 4),
                    decoration: BoxDecoration(color: SD.red, borderRadius: BorderRadius.circular(8)),
                    child: const Text('SHIFT',
                        style: TextStyle(fontWeight: FontWeight.w900, letterSpacing: 2, color: Colors.white)),
                  ),
                ),
              ]),
            ),
          ),
        ),
      ),
    );
  }
}

class _RpmPainter extends CustomPainter {
  final double value, max, limit;
  _RpmPainter({required this.value, required this.max, required this.limit});

  static const _start = math.pi * 150 / 180; // 150°
  static const _sweep = math.pi * 240 / 180; // 240°
  static const _segments = 40;

  @override
  void paint(Canvas canvas, Size size) {
    final c = Offset(size.width / 2, size.height * 0.56);
    final r = math.min(size.width / 2, size.height * 0.56) - 10;
    final rect = Rect.fromCircle(center: c, radius: r);

    final segSweep = _sweep / _segments;
    final lit = (value / max).clamp(0.0, 1.0) * _segments;
    for (var i = 0; i < _segments; i++) {
      final segRpm = (i + 1) * max / _segments;
      final color = segRpm >= limit
          ? SD.red
          : segRpm >= limit * 0.8
              ? SD.yellow
              : SD.accent;
      final on = i < lit;
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 18
        ..strokeCap = StrokeCap.butt
        ..color = on ? color : color.withValues(alpha: 0.12);
      canvas.drawArc(rect, _start + i * segSweep + 0.012, segSweep - 0.024, false, p);
    }

    // Tick labels every 1000 rpm.
    final tp = TextPainter(textDirection: TextDirection.ltr);
    for (var k = 0; k <= max ~/ 1000; k++) {
      final a = _start + _sweep * (k * 1000 / max);
      final pos = c + Offset(math.cos(a), math.sin(a)) * (r - 30);
      tp.text = TextSpan(
          text: '$k', style: const TextStyle(color: SD.textFaint, fontSize: 12, fontWeight: FontWeight.w600));
      tp.layout();
      tp.paint(canvas, pos - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(_RpmPainter old) => old.value != value || old.max != max || old.limit != limit;
}

/// Compact metric tile with a big value and a horizontal bar.
class MetricTile extends StatelessWidget {
  final String label;
  final String value;
  final String unit;
  final double fraction; // 0..1
  final Color color;
  final String? status;
  const MetricTile({
    super.key,
    required this.label,
    required this.value,
    required this.unit,
    required this.fraction,
    required this.color,
    this.status,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: SD.surface, borderRadius: BorderRadius.circular(SD.radius)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Text(label,
              style: const TextStyle(color: SD.textDim, fontWeight: FontWeight.w700, fontSize: 12, letterSpacing: 1)),
          const Spacer(),
          if (status != null)
            Text(status!, style: TextStyle(color: color, fontWeight: FontWeight.w800, fontSize: 11)),
        ]),
        const SizedBox(height: 8),
        Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
          Text(value,
              style: TextStyle(
                  fontSize: 40,
                  fontWeight: FontWeight.w800,
                  fontFeatures: const [FontFeature.tabularFigures()],
                  color: color == SD.red || color == SD.yellow ? color : SD.text)),
          const SizedBox(width: 4),
          Text(unit, style: const TextStyle(color: SD.textDim, fontSize: 16, fontWeight: FontWeight.w600)),
        ]),
        const SizedBox(height: 10),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: TweenAnimationBuilder<double>(
            tween: Tween(end: fraction.clamp(0.0, 1.0)),
            duration: const Duration(milliseconds: 180),
            builder: (_, v, _) => LinearProgressIndicator(
              value: v,
              minHeight: 8,
              backgroundColor: SD.outline,
              valueColor: AlwaysStoppedAnimation(color),
            ),
          ),
        ),
      ]),
    );
  }
}
