part of 'fullscreen_panel.dart';

// Needle-gauge panels: "Clássico" (black analog dials) and "Tecnológico"
// (two digital-style dials with a data card in the middle).

enum _GaugeStyle { classic, tech }

const _cyan = Color(0xFF2FD8F0);

/// Round gauge with a needle. The needle eases just enough between telemetry
/// updates (~20 per second) to look like a real instrument, while staying close
/// to real time — a short ease, so it tracks the engine with minimal lag.
class _Gauge extends StatelessWidget {
  final double value, max, redFrom, majorStep, labelDiv;
  final String unit;
  final _GaugeStyle style;
  final bool shift;
  final String? center; // big number in the middle (tech style)
  final String? bottomLabel; // name printed low on the face (e.g. "ÓLEO")
  final int tickDecimals; // decimals on the number ring (0.5 steps -> 1)
  const _Gauge({
    required this.value,
    required this.max,
    required this.redFrom,
    required this.majorStep,
    required this.labelDiv,
    required this.unit,
    required this.style,
    this.shift = false,
    this.center,
    this.bottomLabel,
    this.tickDecimals = 0,
  });

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 1,
      child: TweenAnimationBuilder<double>(
        tween: Tween(end: value.clamp(0, max).toDouble()),
        duration: const Duration(milliseconds: 70),
        builder: (_, v, _) => CustomPaint(
          painter: _GaugePainter(
            value: v,
            max: max,
            redFrom: redFrom,
            majorStep: majorStep,
            labelDiv: labelDiv,
            unit: unit,
            style: style,
            shift: shift,
            center: center,
            bottomLabel: bottomLabel,
            tickDecimals: tickDecimals,
          ),
        ),
      ),
    );
  }
}

class _GaugePainter extends CustomPainter {
  final double value, max, redFrom, majorStep, labelDiv;
  final String unit;
  final _GaugeStyle style;
  final bool shift;
  final String? center;
  final String? bottomLabel;
  final int tickDecimals;
  _GaugePainter({
    required this.value,
    required this.max,
    required this.redFrom,
    required this.majorStep,
    required this.labelDiv,
    required this.unit,
    required this.style,
    required this.shift,
    required this.center,
    required this.bottomLabel,
    required this.tickDecimals,
  });

  String _tickText(double v) {
    final n = v / labelDiv;
    final s = n.toStringAsFixed(tickDecimals);
    return tickDecimals == 0 ? s : s.replaceAll('.', ',');
  }

  static const _start = math.pi * 0.75, _sweep = math.pi * 1.5;

  double _angle(double v) => _start + _sweep * (v / max).clamp(0.0, 1.0);
  Offset _at(Offset c, double a, double r) => c + Offset(math.cos(a), math.sin(a)) * r;

  void _label(Canvas canvas, String s, Offset at, double size, Color color, {FontWeight weight = FontWeight.w700}) {
    final tp = TextPainter(
      text: TextSpan(
        text: s,
        style: TextStyle(color: color, fontSize: size, fontWeight: weight, height: 1),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, at - Offset(tp.width / 2, tp.height / 2));
  }

  @override
  void paint(Canvas canvas, Size s) {
    final c = s.center(Offset.zero);
    final r = s.shortestSide / 2;
    style == _GaugeStyle.classic ? _classic(canvas, c, r) : _tech(canvas, c, r);
  }

  // ------------------------------------------------------------ classic
  void _classic(Canvas canvas, Offset c, double r) {
    // bezel and black face
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const LinearGradient(
          begin: Alignment.topLeft,
          end: Alignment.bottomRight,
          colors: [Color(0xFF8A8D93), Color(0xFF2A2B2E), Color(0xFF6B6E74)],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawCircle(
      c,
      r * 0.93,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFF1C1C1E), Color(0xFF050505)],
        ).createShader(Rect.fromCircle(center: c, radius: r * 0.93)),
    );

    // red zone band
    if (redFrom < max) {
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r * 0.80),
        _angle(redFrom),
        _angle(max) - _angle(redFrom),
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.05
          ..color = const Color(0xFFD8232A),
      );
    }

    // ticks: majors with numbers, 4 minors between
    final minor = majorStep / 5;
    for (var v = 0.0; v <= max + 0.001; v += minor) {
      final a = _angle(v);
      final major = (v / majorStep - (v / majorStep).round()).abs() < 0.001;
      final p = Paint()
        ..color = Colors.white
        ..strokeWidth = major ? r * 0.035 : r * 0.012
        ..strokeCap = StrokeCap.butt;
      canvas.drawLine(_at(c, a, r * (major ? 0.74 : 0.80)), _at(c, a, r * 0.88), p);
      if (major) {
        _label(canvas, _tickText(v), _at(c, a, r * 0.60), r * 0.12, Colors.white, weight: FontWeight.w800);
      }
    }

    // bottom label + unit (pressure dials) or maker mark + unit (tachometer)
    if (bottomLabel != null) {
      _label(canvas, bottomLabel!, c + Offset(0, r * 0.30), r * 0.14, Colors.white, weight: FontWeight.w900);
      _label(canvas, unit, c + Offset(0, r * 0.47), r * 0.06, const Color(0xFFBFC2C8), weight: FontWeight.w700);
    } else {
      _label(canvas, unit, c + Offset(0, r * 0.27), r * 0.07, Colors.white, weight: FontWeight.w800);
      _label(canvas, 'AP', c + Offset(0, -r * 0.30), r * 0.13, Colors.white, weight: FontWeight.w900);
    }

    // SHIFT window (only on gauges with a red line, i.e. the tachometer)
    if (redFrom < max && bottomLabel == null) _shiftWindow(canvas, c, r);

    _needle(canvas, c, r);
  }

  void _shiftWindow(Canvas canvas, Offset c, double r) {
    final win = RRect.fromRectAndRadius(
      Rect.fromCenter(center: c + Offset(0, r * 0.50), width: r * 0.44, height: r * 0.20),
      Radius.circular(r * 0.03),
    );
    canvas.drawRRect(win, Paint()..color = shift ? const Color(0xFFFF3B30) : const Color(0xFF151515));
    canvas.drawRRect(
      win,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = 1.5
        ..color = const Color(0xFF3A3A3A),
    );
    _label(
      canvas,
      'SHIFT',
      win.center,
      r * 0.10,
      shift ? Colors.white : const Color(0xFF3C3C3C),
      weight: FontWeight.w900,
    );
  }

  void _needle(Canvas canvas, Offset c, double r) {
    // needle: red, from behind the hub to the tick ring
    final a = _angle(value);
    canvas.drawLine(
      _at(c, a + math.pi, r * 0.12),
      _at(c, a, r * 0.84),
      Paint()
        ..color = const Color(0xFFFF3B1F)
        ..strokeWidth = r * 0.035
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(c, r * 0.11, Paint()..color = const Color(0xFF0A0A0A));
    canvas.drawCircle(
      c,
      r * 0.11,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.015
        ..color = const Color(0xFF444444),
    );
  }

  // --------------------------------------------------------------- tech
  void _tech(Canvas canvas, Offset c, double r) {
    // silver ring and dark face
    canvas.drawCircle(
      c,
      r,
      Paint()
        ..shader = const SweepGradient(
          colors: [Color(0xFFE8EBF0), Color(0xFF6C7380), Color(0xFFE8EBF0), Color(0xFF6C7380), Color(0xFFE8EBF0)],
        ).createShader(Rect.fromCircle(center: c, radius: r)),
    );
    canvas.drawCircle(
      c,
      r * 0.95,
      Paint()
        ..shader = const RadialGradient(
          colors: [Color(0xFF1B222C), Color(0xFF07090D)],
        ).createShader(Rect.fromCircle(center: c, radius: r * 0.95)),
    );

    // segmented cyan bar: lit up to the value
    const segs = 60;
    final seg = _sweep / segs;
    for (var i = 0; i < segs; i++) {
      final v = (i + 1) * max / segs;
      final lit = v <= value + max / segs * 0.5;
      final red = v > redFrom;
      final col = red ? const Color(0xFFFF3B4E) : _cyan;
      final len = 0.07 + 0.05 * (i / segs);
      canvas.drawArc(
        Rect.fromCircle(center: c, radius: r * (0.88 - len / 2)),
        _start + i * seg,
        seg * 0.62,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * len
          ..color = lit ? col : col.withValues(alpha: 0.08),
      );
    }
    // numbers and major ticks inside the bar; red ones past the red line
    for (var v = 0.0; v <= max + 0.001; v += majorStep) {
      final a = _angle(v);
      final red = v > redFrom;
      final col = red ? const Color(0xFFFF3B4E) : const Color(0xFFDDE3EA);
      canvas.drawLine(
        _at(c, a, r * 0.70),
        _at(c, a, r * 0.76),
        Paint()
          ..color = col
          ..strokeWidth = r * 0.02,
      );
      _label(canvas, (v / labelDiv).round().toString(), _at(c, a, r * 0.60), r * 0.10, col);
    }

    // value in the middle, unit under it
    if (center != null) {
      _label(canvas, center!, c + Offset(0, r * 0.30), r * 0.20, Colors.white, weight: FontWeight.w600);
    }
    _label(canvas, unit, c + Offset(0, r * 0.50), r * 0.065, const Color(0xFF8C96A3), weight: FontWeight.w600);

    // thin red needle and ring hub
    final a = _angle(value);
    canvas.drawLine(
      _at(c, a, r * 0.16),
      _at(c, a, r * 0.90),
      Paint()
        ..color = const Color(0xFFFF2D2D)
        ..strokeWidth = r * 0.022
        ..strokeCap = StrokeCap.round,
    );
    canvas.drawCircle(
      c,
      r * 0.15,
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r * 0.012
        ..color = const Color(0xFF4A5563),
    );
  }

  @override
  bool shouldRepaint(_GaugePainter o) =>
      o.value != value ||
      o.shift != shift ||
      o.center != center ||
      o.max != max ||
      o.redFrom != redFrom ||
      o.bottomLabel != bottomLabel;
}


/// A classic/tech needle dial built from any channel. RPM keeps the tach look
/// (red zone + SHIFT lamp); other channels become a plain 0..max dial.
_Gauge _channelDial(String id, EngineData e, DashConfig c, _GaugeStyle style) {
  final ch = channelById[id]!;
  if (id == 'rpm') {
    return _Gauge(
      value: e.rpm.toDouble(),
      max: c.rpmMax.toDouble(),
      redFrom: c.rpmLimit.toDouble(),
      majorStep: 1000,
      labelDiv: style == _GaugeStyle.tech ? 1000 : 100,
      unit: style == _GaugeStyle.tech ? 'x1000 RPM' : 'RPM x100',
      style: style,
      shift: e.rpm >= c.rpmLimit,
      center: style == _GaugeStyle.tech ? (e.rpm / 1000).toStringAsFixed(1) : null,
    );
  }
  final v = (ch.read(e) ?? 0).toDouble();
  final max = ch.max <= 0 ? 1.0 : ch.max.toDouble();
  final step = _niceStep(max);
  final dec = step < 1 ? 1 : 0;
  return _Gauge(
    value: v.clamp(0, max).toDouble(),
    max: max,
    redFrom: double.infinity,
    majorStep: step,
    labelDiv: 1,
    unit: ch.unit.toUpperCase(),
    style: style,
    bottomLabel: style == _GaugeStyle.classic ? ch.label : null,
    center: style == _GaugeStyle.tech ? v.toStringAsFixed(dec) : null,
    tickDecimals: dec,
  );
}

// ============================================================== Clássico

class _ClassicPanel extends StatelessWidget {
  final EngineData e;
  final DashConfig c;
  final List<String> s;
  const _ClassicPanel({required this.e, required this.c, required this.s});

  Widget _mini(String label, String value, Color color) => Expanded(
    child: Container(
      margin: const EdgeInsets.symmetric(vertical: 4),
      decoration: BoxDecoration(
        color: const Color(0xFF0E0E0F),
        borderRadius: BorderRadius.circular(10),
        border: Border.all(color: const Color(0xFF2A2A2C)),
      ),
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
      child: Column(
        children: [
          FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(label, style: const TextStyle(color: SD.textDim, fontSize: 10, letterSpacing: 1.5)),
      ),
          Expanded(child: _Fit(value, color: color)),
        ],
      ),
    ),
  );

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          flex: 5,
          child: Center(child: _channelDial(s[0], e, c, _GaugeStyle.classic)),
        ),
        Expanded(
          flex: 1,
          child: Column(
            children: [
              _mini(_label(s[2]), _boxText(s[2], e), SD.accent),
              for (final id in s.skip(3).take(2))
                _mini(channelById[id]!.label, _val(id, e), _alert(id, e, c) ?? SD.text),
            ],
          ),
        ),
        Expanded(
          flex: 5,
          child: Center(child: _channelDial(s[1], e, c, _GaugeStyle.classic)),
        ),
      ],
    );
  }
}

// =========================================================== Tecnológico

class _TechPanel extends StatelessWidget {
  final EngineData e;
  final DashConfig c;
  final List<String> s;
  const _TechPanel({required this.e, required this.c, required this.s});

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: const BoxDecoration(gradient: RadialGradient(radius: 1.2, colors: [Color(0xFF0C141B), Colors.black])),
      child: Row(
        children: [
          Expanded(flex: 5, child: Center(child: _channelDial(s[0], e, c, _GaugeStyle.tech))),
          // Fixed design size, scaled to the space: never overflows on any phone.
          Expanded(
            flex: 4,
            child: FittedBox(
              child: SizedBox(
                width: 330,
                height: 300,
                child: _TechCard(e: e, c: c, s: s),
              ),
            ),
          ),
          Expanded(flex: 5, child: Center(child: _channelDial(s[1], e, c, _GaugeStyle.tech))),
        ],
      ),
    );
  }
}

/// Center card of the tech panel: TPS/engine bars, speed, gear, RPM, five
/// values and a status line.
class _TechCard extends StatelessWidget {
  final EngineData e;
  final DashConfig c;
  final List<String> s;
  const _TechCard({required this.e, required this.c, required this.s});

  static const _dim = Color(0xFF7D8894);

  Widget _bar(String label, double frac, String value, Color color) => Expanded(
    child: Row(
      children: [
        Text(label, style: const TextStyle(color: _dim, fontSize: 9, letterSpacing: 1)),
        const SizedBox(width: 6),
        Expanded(
          child: ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: frac,
              minHeight: 5,
              backgroundColor: const Color(0xFF1E2833),
              color: color,
            ),
          ),
        ),
        const SizedBox(width: 6),
        Text(value, style: const TextStyle(color: Colors.white, fontSize: 10)),
      ],
    ),
  );

  Widget _big(String value, String unit) => Expanded(
    child: FittedBox(
      fit: BoxFit.scaleDown,
      child: Column(
        children: [
          Text(
            value,
            style: const TextStyle(
              color: Colors.white,
              fontSize: 40,
              fontWeight: FontWeight.w500,
              fontFeatures: [FontFeature.tabularFigures()],
            ),
          ),
          Text(unit, style: const TextStyle(color: _dim, fontSize: 9, letterSpacing: 2)),
        ],
      ),
    ),
  );

  Widget _cell(String label, String id) {
    final alert = _alert(id, e, c);
    return Expanded(
      child: Column(
        children: [
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(label, style: const TextStyle(color: _dim, fontSize: 8, letterSpacing: 1)),
          ),
          const SizedBox(height: 4),
          FittedBox(
            fit: BoxFit.scaleDown,
            child: Text(
              _val(id, e),
              style: TextStyle(color: alert ?? Colors.white, fontSize: 17, fontWeight: FontWeight.w500),
            ),
          ),
          const SizedBox(height: 2),
          Text(channelById[id]!.unit.toUpperCase(), style: const TextStyle(color: _dim, fontSize: 7)),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final temp = e.temp;
    final tempColor = _alert('temp', e, c) ?? _cyan;
    final twoStep = (e['twoStep'] ?? 0) >= 0.5;
    final source = DashLink.instance.source;
    return Container(
      padding: const EdgeInsets.fromLTRB(18, 12, 18, 10),
      decoration: BoxDecoration(
        color: const Color(0xFF0B1016),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF3A4654), width: 1.5),
      ),
      child: Column(
        children: [
          SizedBox(
            height: 16,
            child: Row(
              children: [
                _bar('TPS', e.tps / 100, '${e.tps.round()}%', _cyan),
                const SizedBox(width: 14),
                _bar('ENG', ((temp - 40) / 90).clamp(0.0, 1.0), '${temp.round()}°', tempColor),
              ],
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              _big(_val(s[0], e).split('.').first, _label(s[0])),
              const SizedBox(width: 8),
              Container(
                width: 46,
                height: 62,
                alignment: Alignment.center,
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(10),
                  border: Border.all(color: _cyan, width: 2),
                  boxShadow: [BoxShadow(color: _cyan.withValues(alpha: 0.35), blurRadius: 12)],
                ),
                child: FittedBox(
                  child: Text(
                    _boxText(s[2], e),
                    style: const TextStyle(color: _cyan, fontSize: 34, fontWeight: FontWeight.w600),
                  ),
                ),
              ),
              const SizedBox(width: 8),
              _big(_val(s[1], e).split('.').first, _label(s[1])),
            ],
          ),
          const Divider(color: Color(0xFF26313D), height: 22),
          Row(
            children: [
              for (final id in s.skip(3).take(5)) _cell(channelById[id]!.label, id),
            ],
          ),
          const Spacer(),
          const Divider(color: Color(0xFF26313D), height: 14),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceBetween,
            children: [
              Text(
                '2-STEP',
                style: TextStyle(
                  color: twoStep ? SD.yellow : const Color(0xFF3A4450),
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
              Text(
                'SHIFT ${c.rpmLimit}',
                style: TextStyle(color: e.rpm >= c.rpmLimit ? SD.red : _dim, fontSize: 10, fontWeight: FontWeight.w600),
              ),
              Text(
                source == 'FT' ? 'FT ● BT' : '$source ● BT',
                style: TextStyle(
                  color: source == 'FT' ? SD.green : SD.yellow,
                  fontSize: 10,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// =============================================================== Três relógios

/// A "nice" major-tick step so a 0..max dial has ~8 evenly labelled majors.
double _niceStep(double max) {
  const steps = [0.25, 0.5, 1, 2, 2.5, 5, 10, 20, 25, 50, 100, 200, 500, 1000];
  final target = max / 8;
  for (final s in steps) {
    if (s >= target) return s.toDouble();
  }
  return steps.last.toDouble();
}

/// Round black pressure dial built from any channel, used by the triple panel.
class _PressureGauge extends StatelessWidget {
  final String id;
  final EngineData e;
  const _PressureGauge({required this.id, required this.e});

  @override
  Widget build(BuildContext context) {
    final ch = channelById[id]!;
    final v = ch.read(e) ?? 0;
    final max = ch.max <= 0 ? 1.0 : ch.max.toDouble();
    final step = _niceStep(max);
    // Short name so it does not collide with the bottom numbers.
    final short = ch.label
        .replaceAll('PRESSÃO ', '')
        .replaceAll('TEMP ', 'T.')
        .replaceAll('PRESSÃO', '');
    return Column(children: [
      Expanded(
        child: _Gauge(
          value: v.clamp(0, max).toDouble(),
          max: max,
          redFrom: double.infinity,
          majorStep: step,
          labelDiv: 1,
          unit: ch.unit.isEmpty ? '' : 'PRESS ${ch.unit}',
          style: _GaugeStyle.classic,
          bottomLabel: short,
          tickDecimals: step < 1 ? 1 : 0,
        ),
      ),
    ]);
  }
}

class _TriplePanel extends StatelessWidget {
  final EngineData e;
  final DashConfig c;
  final List<String> s;
  const _TriplePanel({required this.e, required this.c, required this.s});

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        for (final id in s.take(3))
          Expanded(
            child: Padding(
              padding: const EdgeInsets.all(6),
              child: _PressureGauge(id: id, e: e),
            ),
          ),
      ],
    );
  }
}
