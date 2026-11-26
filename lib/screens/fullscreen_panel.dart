import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/channels.dart';
import '../services/dash_link.dart';
import '../services/panel_slots.dart';
import '../theme.dart';

part 'gauge_panels.dart';

/// Ready-made full-screen panels for the phone lying sideways in the car.
class PanelModel {
  final String id;
  final String name;
  final String description;
  final IconData icon;
  /// Default channel of each customizable field, in order.
  final List<String> slots;
  final Widget Function(EngineData e, DashConfig c, List<String> s) build;
  const PanelModel(this.id, this.name, this.description, this.icon, this.slots, this.build);

  /// Fields as the user customized them (defaults where not set).
  List<String> get current => PanelSlots.instance.resolve(id, slots, channelById.containsKey);

  Widget render(EngineData e, DashConfig c) => build(e, c, current);
}

final List<PanelModel> panelModels = [
  PanelModel('corrida', 'Corrida', 'LEDs de shift, RPM grande, marcha e 4 valores', Icons.sports_score,
      ['tps', 'temp', 'map', 'lambda'], (e, c, s) => _RacePanel(e: e, c: c, s: s)),
  PanelModel('taco', 'Tacômetro', 'Conta-giros em arco com 6 valores ao lado', Icons.speed,
      ['speed', 'tps', 'temp', 'map', 'oil', 'batt'], (e, c, s) => _TachPanel(e: e, c: c, s: s)),
  PanelModel('arrancada', 'Arrancada', 'Marcha gigante, TPS, MAP, 2-step e corte', Icons.flag,
      ['rpm', 'map'], (e, c, s) => _DragPanel(e: e, c: c, s: s)),
  PanelModel('pista', 'Pista', 'Velocidade no centro, barra de RPM e 6 valores', Icons.route,
      ['tps', 'lambda', 'oil', 'temp', 'oilT', 'fuel'], (e, c, s) => _TrackPanel(e: e, c: c, s: s)),
  PanelModel('diag', 'Diagnóstico', '12 valores com barra, para conferir o motor', Icons.monitor_heart_outlined,
      ['rpm', 'tps', 'temp', 'map', 'oil', 'fuel', 'batt', 'lambda', 'airT', 'oilT', 'injA', 'egt'],
      (e, c, s) => _DiagPanel(e: e, c: c, s: s)),
  PanelModel('noturno', 'Noturno', 'Tudo em vermelho escuro para dirigir à noite', Icons.dark_mode_outlined,
      ['tps', 'temp', 'lambda'], (e, c, s) => _NightPanel(e: e, c: c, s: s)),
  PanelModel('classico', 'Clássico', 'Relógios analógicos de ponteiro com luz de SHIFT', Icons.av_timer,
      ['temp', 'tps'], (e, c, s) => _ClassicPanel(e: e, c: c, s: s)),
  PanelModel('tecno', 'Tecnológico', 'Dois relógios digitais com painel central de dados', Icons.blur_circular,
      ['batt', 'fuel', 'lambda', 'oil', 'map'], (e, c, s) => _TechPanel(e: e, c: c, s: s)),
  PanelModel('triplo', 'Três relógios', 'Três manômetros redondos (óleo, comb., turbo), customizáveis',
      Icons.speed_outlined, ['oil', 'fuel', 'map'], (e, c, s) => _TriplePanel(e: e, c: c, s: s)),
];

const _prefKey = 'fullscreenPanel';

Future<String?> lastPanelId() async => (await SharedPreferences.getInstance()).getString(_prefKey);

/// Opens the full-screen landscape panel starting at [startId].
Future<void> openFullscreenPanel(BuildContext context, String startId) {
  return Navigator.of(context).push(PageRouteBuilder(
    pageBuilder: (_, _, _) => FullscreenPanelScreen(startId: startId),
    transitionsBuilder: (_, a, _, child) => FadeTransition(opacity: a, child: child),
  ));
}

class FullscreenPanelScreen extends StatefulWidget {
  final String startId;
  const FullscreenPanelScreen({super.key, required this.startId});

  @override
  State<FullscreenPanelScreen> createState() => _FullscreenPanelScreenState();
}

class _FullscreenPanelScreenState extends State<FullscreenPanelScreen> {
  late final PageController _pages;
  late int _index;
  bool _controls = true;

  @override
  void initState() {
    super.initState();
    _index = math.max(0, panelModels.indexWhere((m) => m.id == widget.startId));
    _pages = PageController(initialPage: _index);
    SystemChrome.setPreferredOrientations([DeviceOrientation.landscapeLeft, DeviceOrientation.landscapeRight]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.immersiveSticky);
    _save();
    _hideControlsSoon();
  }

  @override
  void dispose() {
    SystemChrome.setPreferredOrientations([]);
    SystemChrome.setEnabledSystemUIMode(SystemUiMode.edgeToEdge);
    _pages.dispose();
    super.dispose();
  }

  Future<void> _save() async =>
      (await SharedPreferences.getInstance()).setString(_prefKey, panelModels[_index].id);

  void _hideControlsSoon() {
    Future.delayed(const Duration(seconds: 3), () {
      if (mounted) setState(() => _controls = false);
    });
  }

  @override
  Widget build(BuildContext context) {
    final link = DashLink.instance;
    return Scaffold(
      backgroundColor: Colors.black,
      body: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: () {
          setState(() => _controls = !_controls);
          if (_controls) _hideControlsSoon();
        },
        child: Stack(children: [
          PageView.builder(
            controller: _pages,
            itemCount: panelModels.length,
            onPageChanged: (i) {
              setState(() => _index = i);
              _save();
            },
            itemBuilder: (_, i) => ListenableBuilder(
              listenable: link,
              builder: (_, _) => _ShiftFlash(
                on: link.engine.rpm >= link.config.rpmLimit && panelModels[i].id != 'noturno',
                child: Padding(
                  padding: const EdgeInsets.all(14),
                  child: panelModels[i].render(link.engine, link.config),
                ),
              ),
            ),
          ),
          // Controls: model name, page dots and close. Tap the screen to show them.
          AnimatedOpacity(
            opacity: _controls ? 1 : 0,
            duration: const Duration(milliseconds: 250),
            child: IgnorePointer(
              ignoring: !_controls,
              child: Align(
                alignment: Alignment.topCenter,
                child: Container(
                  margin: const EdgeInsets.only(top: 8),
                  padding: const EdgeInsets.fromLTRB(16, 4, 4, 4),
                  decoration: BoxDecoration(color: Colors.black87, borderRadius: BorderRadius.circular(30)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(panelModels[_index].name,
                        style: const TextStyle(color: SD.text, fontWeight: FontWeight.w700)),
                    const SizedBox(width: 12),
                    for (var i = 0; i < panelModels.length; i++)
                      Container(
                        width: 7,
                        height: 7,
                        margin: const EdgeInsets.symmetric(horizontal: 3),
                        decoration: BoxDecoration(
                            shape: BoxShape.circle, color: i == _index ? SD.accent : SD.textFaint),
                      ),
                    const SizedBox(width: 6),
                    if (!link.isLive)
                      const Padding(
                        padding: EdgeInsets.only(right: 4),
                        child: Text('sem dados', style: TextStyle(color: SD.yellow, fontSize: 12)),
                      ),
                    IconButton(
                      tooltip: 'Sair da tela cheia',
                      onPressed: () => Navigator.pop(context),
                      icon: const Icon(Icons.close, color: SD.text),
                    ),
                  ]),
                ),
              ),
            ),
          ),
        ]),
      ),
    );
  }
}

// ================================================================= helpers

String _val(String id, EngineData e) {
  final ch = channelById[id]!;
  final v = ch.read(e);
  return v == null ? '--' : ch.text(v);
}

Color? _alert(String id, EngineData e, DashConfig c) {
  final ch = channelById[id]!;
  final v = ch.read(e);
  return v == null || ch.alert == null ? null : ch.alert!(v, e, c);
}

double _frac(String id, EngineData e) {
  final ch = channelById[id]!;
  final v = ch.read(e);
  if (v == null) return 0;
  return ((v - ch.min) / (ch.max - ch.min)).clamp(0.0, 1.0);
}

String _gear(EngineData e) => _val('gear', e) == '--' ? 'N' : _val('gear', e);

/// Text that grows to fill its box.
class _Fit extends StatelessWidget {
  final String text;
  final Color color;
  final FontWeight weight;
  final Alignment alignment;
  const _Fit(this.text, {this.color = SD.text, this.weight = FontWeight.w800, this.alignment = Alignment.center});

  // SizedBox.expand gives FittedBox tight constraints, so the text grows to the box.
  @override
  Widget build(BuildContext context) => SizedBox.expand(
      child: FittedBox(
        fit: BoxFit.contain,
        alignment: alignment,
        child: Text(text,
            style: TextStyle(
                color: color,
                fontWeight: weight,
                height: 1,
                fontFeatures: const [FontFeature.tabularFigures()])),
      ));
}

/// Red flash around the panel at the shift point.
class _ShiftFlash extends StatelessWidget {
  final bool on;
  final Widget child;
  const _ShiftFlash({required this.on, required this.child});

  @override
  Widget build(BuildContext context) => AnimatedContainer(
        duration: const Duration(milliseconds: 80),
        decoration: BoxDecoration(
          color: on ? const Color(0xFF2A0006) : Colors.black,
          border: Border.all(color: on ? SD.red : Colors.transparent, width: 6),
        ),
        child: child,
      );
}

/// Row of shift LEDs: green, yellow, then red near the limit.
class _ShiftLights extends StatelessWidget {
  final int rpm, limit;
  final int count;
  final Color? mono;
  const _ShiftLights({required this.rpm, required this.limit, this.count = 15, this.mono});

  @override
  Widget build(BuildContext context) {
    final start = limit * 0.55;
    final lit = ((rpm - start) / (limit - start) * count).clamp(0, count).floor();
    final blink = rpm >= limit;
    return Row(children: [
      for (var i = 0; i < count; i++)
        Expanded(
          child: Container(
            margin: const EdgeInsets.symmetric(horizontal: 3),
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(6),
              color: () {
                final base = mono ??
                    (i < count * 0.5
                        ? SD.green
                        : i < count * 0.8
                            ? SD.yellow
                            : SD.red);
                return (blink || i < lit) ? (blink ? SD.red : base) : base.withValues(alpha: 0.1);
              }(),
            ),
          ),
        ),
    ]);
  }
}

/// Label + value + unit box.
class _Tile extends StatelessWidget {
  final String id;
  final EngineData e;
  final DashConfig c;
  final bool bar;
  final Color? tint;
  const _Tile(this.id, this.e, this.c, {this.bar = false, this.tint});

  @override
  Widget build(BuildContext context) {
    final ch = channelById[id]!;
    final alert = _alert(id, e, c);
    final color = alert ?? tint ?? SD.text;
    return Container(
      margin: const EdgeInsets.all(4),
      padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
      decoration: BoxDecoration(
        color: alert != null ? alert.withValues(alpha: 0.14) : const Color(0xFF111114),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: alert ?? const Color(0xFF222228)),
      ),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(
            child: Text(ch.label,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                    color: tint?.withValues(alpha: 0.7) ?? SD.textDim,
                    fontWeight: FontWeight.w700,
                    fontSize: 11,
                    letterSpacing: 1)),
          ),
          if (ch.unit.isNotEmpty)
            Text(ch.unit, style: TextStyle(color: tint?.withValues(alpha: 0.6) ?? SD.textFaint, fontSize: 11)),
        ]),
        Expanded(child: _Fit(_val(id, e), color: color, alignment: Alignment.centerLeft)),
        if (bar) ...[
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: _frac(id, e),
              minHeight: 5,
              backgroundColor: const Color(0xFF222228),
              color: alert ?? tint ?? SD.accent,
            ),
          ),
        ],
      ]),
    );
  }
}

Widget _col(List<Widget> tiles) => Column(children: [for (final t in tiles) Expanded(child: t)]);
Widget _row(List<Widget> tiles) => Row(children: [for (final t in tiles) Expanded(child: t)]);

// ================================================================== models

class _RacePanel extends StatelessWidget {
  final EngineData e;
  final DashConfig c;
  final List<String> s;
  const _RacePanel({required this.e, required this.c, required this.s});

  @override
  Widget build(BuildContext context) {
    final rpmColor = _alert('rpm', e, c) ?? SD.text;
    return Column(children: [
      SizedBox(height: 28, child: _ShiftLights(rpm: e.rpm, limit: c.rpmLimit)),
      const SizedBox(height: 8),
      Expanded(
        flex: 5,
        child: Row(children: [
          Expanded(
            flex: 3,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Text('RPM', style: TextStyle(color: SD.textDim, fontWeight: FontWeight.w700, letterSpacing: 2)),
              Expanded(child: _Fit('${e.rpm}', color: rpmColor, alignment: Alignment.centerLeft)),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(
            child: Container(
              decoration: BoxDecoration(
                  border: Border.all(color: SD.accent, width: 3), borderRadius: BorderRadius.circular(16)),
              padding: const EdgeInsets.all(10),
              child: _Fit(_gear(e), color: SD.accent),
            ),
          ),
        ]),
      ),
      const SizedBox(height: 6),
      Expanded(flex: 3, child: _row([_Tile(s[0], e, c, bar: true), _Tile(s[1], e, c, bar: true),
        _Tile(s[2], e, c, bar: true), _Tile(s[3], e, c, bar: true)])),
    ]);
  }
}

class _TachPanel extends StatelessWidget {
  final EngineData e;
  final DashConfig c;
  final List<String> s;
  const _TachPanel({required this.e, required this.c, required this.s});

  @override
  Widget build(BuildContext context) {
    return Row(children: [
      Expanded(
        flex: 5,
        child: CustomPaint(
          painter: _ArcTach(rpm: e.rpm.toDouble(), max: c.rpmMax.toDouble(), limit: c.rpmLimit.toDouble()),
          child: Center(
            child: FractionallySizedBox(
              widthFactor: 0.5,
              heightFactor: 0.42,
              child: Column(children: [
                Expanded(flex: 3, child: _Fit('${e.rpm}', color: _alert('rpm', e, c) ?? SD.text)),
                const Text('RPM', style: TextStyle(color: SD.textDim, letterSpacing: 3)),
                Expanded(flex: 2, child: _Fit(_gear(e), color: SD.accent)),
              ]),
            ),
          ),
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        flex: 4,
        child: Row(children: [
          Expanded(child: _col([_Tile(s[0], e, c), _Tile(s[1], e, c), _Tile(s[2], e, c)])),
          Expanded(child: _col([_Tile(s[3], e, c), _Tile(s[4], e, c), _Tile(s[5], e, c)])),
        ]),
      ),
    ]);
  }
}

class _DragPanel extends StatelessWidget {
  final EngineData e;
  final DashConfig c;
  final List<String> s;
  const _DragPanel({required this.e, required this.c, required this.s});

  Widget _flag(String label, bool on, Color color) => Expanded(
        child: Container(
          margin: const EdgeInsets.all(4),
          decoration: BoxDecoration(
            color: on ? color : const Color(0xFF111114),
            borderRadius: BorderRadius.circular(14),
            border: Border.all(color: on ? color : const Color(0xFF222228)),
          ),
          alignment: Alignment.center,
          child: Text(label,
              style: TextStyle(
                  color: on ? Colors.black : SD.textFaint, fontWeight: FontWeight.w900, fontSize: 20, letterSpacing: 2)),
        ),
      );

  @override
  Widget build(BuildContext context) {
    final twoStep = (e['twoStep'] ?? 0) >= 0.5;
    final cut = (e['cut'] ?? 0) > 0;
    return Column(children: [
      SizedBox(height: 24, child: _ShiftLights(rpm: e.rpm, limit: c.rpmLimit, count: 11)),
      const SizedBox(height: 8),
      Expanded(
        child: Row(children: [
          // vertical TPS bar
          SizedBox(
            width: 56,
            child: Column(children: [
              const Text('TPS', style: TextStyle(color: SD.textDim, fontWeight: FontWeight.w700)),
              const SizedBox(height: 4),
              Expanded(
                child: Container(
                  decoration: BoxDecoration(color: const Color(0xFF111114), borderRadius: BorderRadius.circular(12)),
                  alignment: Alignment.bottomCenter,
                  child: FractionallySizedBox(
                    heightFactor: _frac('tps', e),
                    child: Container(
                        decoration:
                            BoxDecoration(color: SD.green, borderRadius: BorderRadius.circular(12))),
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text('${e.tps.round()}%', style: const TextStyle(color: SD.text, fontWeight: FontWeight.w800)),
            ]),
          ),
          const SizedBox(width: 12),
          Expanded(flex: 4, child: _Fit(_gear(e), color: SD.accent, weight: FontWeight.w900)),
          const SizedBox(width: 12),
          Expanded(
            flex: 3,
            child: Column(children: [
              Expanded(flex: 2, child: _Tile(s[0], e, c)),
              Expanded(flex: 2, child: _Tile(s[1], e, c, bar: true)),
              Expanded(child: Row(children: [_flag('2-STEP', twoStep, SD.yellow), _flag('CORTE', cut, SD.red)])),
            ]),
          ),
        ]),
      ),
    ]);
  }
}

class _TrackPanel extends StatelessWidget {
  final EngineData e;
  final DashConfig c;
  final List<String> s;
  const _TrackPanel({required this.e, required this.c, required this.s});

  @override
  Widget build(BuildContext context) {
    final f = (e.rpm / c.rpmMax).clamp(0.0, 1.0);
    final over = e.rpm >= c.rpmLimit;
    return Column(children: [
      // horizontal RPM bar with limit mark
      SizedBox(
        height: 34,
        child: LayoutBuilder(builder: (_, box) {
          final limitX = box.maxWidth * (c.rpmLimit / c.rpmMax).clamp(0.0, 1.0);
          return Stack(children: [
            Container(
                decoration: BoxDecoration(color: const Color(0xFF111114), borderRadius: BorderRadius.circular(8))),
            FractionallySizedBox(
              widthFactor: f,
              child: Container(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(8),
                  gradient: LinearGradient(colors: over ? [SD.red, SD.red] : [SD.accentDim, SD.accent]),
                ),
              ),
            ),
            Positioned(left: limitX - 1.5, top: 0, bottom: 0, child: Container(width: 3, color: SD.red)),
            Center(
              child: Text('${e.rpm} RPM',
                  style: const TextStyle(color: SD.text, fontWeight: FontWeight.w800, letterSpacing: 1)),
            ),
          ]);
        }),
      ),
      const SizedBox(height: 8),
      Expanded(
        child: Row(children: [
          Expanded(flex: 2, child: _col([_Tile(s[0], e, c), _Tile(s[1], e, c), _Tile(s[2], e, c)])),
          Expanded(
            flex: 4,
            child: Column(children: [
              Expanded(flex: 4, child: _Fit(_val('speed', e).split('.').first, weight: FontWeight.w900)),
              const Text('km/h', style: TextStyle(color: SD.textDim, letterSpacing: 2)),
              Expanded(
                flex: 2,
                child: Row(children: [
                  const Expanded(
                    child: Align(
                      alignment: Alignment.centerRight,
                      child: Text('MARCHA  ', style: TextStyle(color: SD.textDim, letterSpacing: 2)),
                    ),
                  ),
                  Expanded(child: _Fit(_gear(e), color: SD.accent, alignment: Alignment.centerLeft)),
                ]),
              ),
            ]),
          ),
          Expanded(flex: 2, child: _col([_Tile(s[3], e, c), _Tile(s[4], e, c), _Tile(s[5], e, c)])),
        ]),
      ),
    ]);
  }
}

class _DiagPanel extends StatelessWidget {
  final EngineData e;
  final DashConfig c;
  final List<String> s;
  const _DiagPanel({required this.e, required this.c, required this.s});

  @override
  Widget build(BuildContext context) => Column(children: [
        for (var r = 0; r < 3; r++)
          Expanded(child: _row([for (var k = 0; k < 4; k++) _Tile(s[r * 4 + k], e, c, bar: true)])),
      ]);
}

class _NightPanel extends StatelessWidget {
  final EngineData e;
  final DashConfig c;
  final List<String> s;
  const _NightPanel({required this.e, required this.c, required this.s});

  static const _red = Color(0xFFB0121C);

  @override
  Widget build(BuildContext context) {
    return Column(children: [
      SizedBox(height: 14, child: _ShiftLights(rpm: e.rpm, limit: c.rpmLimit, count: 20, mono: _red)),
      const SizedBox(height: 8),
      Expanded(
        child: Row(children: [
          Expanded(flex: 4, child: _Fit('${e.rpm}', color: _red, weight: FontWeight.w300)),
          const SizedBox(width: 16),
          Expanded(child: _Fit(_gear(e), color: _red)),
        ]),
      ),
      SizedBox(
        height: 90,
        child: _row([_Tile(s[0], e, c, tint: _red), _Tile(s[1], e, c, tint: _red), _Tile(s[2], e, c, tint: _red)]),
      ),
    ]);
  }
}

/// Arc tachometer drawn in segments, red from the shift point up.
class _ArcTach extends CustomPainter {
  final double rpm, max, limit;
  _ArcTach({required this.rpm, required this.max, required this.limit});

  static const _start = math.pi * 0.75, _sweep = math.pi * 1.5, _segs = 48;

  @override
  void paint(Canvas canvas, Size s) {
    final r = math.min(s.width, s.height) / 2 - 8;
    final c = Offset(s.width / 2, s.height / 2 + r * 0.08);
    final rect = Rect.fromCircle(center: c, radius: r);
    final lit = (rpm / max).clamp(0.0, 1.0) * _segs;
    final seg = _sweep / _segs;
    for (var i = 0; i < _segs; i++) {
      final segRpm = (i + 1) * max / _segs;
      final base = segRpm > limit ? SD.red : (segRpm > limit * 0.85 ? SD.yellow : SD.accent);
      canvas.drawArc(
        rect,
        _start + i * seg,
        seg * 0.7,
        false,
        Paint()
          ..style = PaintingStyle.stroke
          ..strokeWidth = r * 0.14
          ..color = i < lit ? base : base.withValues(alpha: 0.1),
      );
    }
    // thousand marks
    final tp = TextPainter(textDirection: TextDirection.ltr);
    for (var k = 0; k * 1000 <= max; k++) {
      final a = _start + _sweep * (k * 1000 / max);
      final p = c + Offset(math.cos(a), math.sin(a)) * (r * 0.76);
      tp.text = TextSpan(text: '$k', style: TextStyle(color: SD.textDim, fontSize: r * 0.09, fontWeight: FontWeight.w700));
      tp.layout();
      tp.paint(canvas, p - Offset(tp.width / 2, tp.height / 2));
    }
  }

  @override
  bool shouldRepaint(_ArcTach o) => o.rpm != rpm || o.max != max || o.limit != limit;
}

/// Sample values so previews look alive even with nothing connected.
const _sampleEngine = EngineData(rpm: 5400, tps: 62, temp: 88, can: {
  'map': 1.42, 'oil': 4.8, 'fuel': 3.0, 'batt': 13.9, 'lambda': 0.86, 'gear': 4, 'speed': 142,
  'ign': 24, 'airT': 34, 'oilT': 96, 'injA': 8.4, 'dutyA': 61, 'egt': 780,
  'an1': 1.8, 'an2': 2.2, 'an3': 0.9,
});

/// Miniature of a full-screen panel: the real widget drawn at phone-landscape
/// size and scaled down, so the preview always matches what opens.
class PanelPreview extends StatelessWidget {
  final PanelModel model;
  final bool live; // live data when connected, sample values otherwise
  const PanelPreview({super.key, required this.model, this.live = false});

  @override
  Widget build(BuildContext context) {
    final link = DashLink.instance;
    final e = live && link.isLive ? link.engine : _sampleEngine;
    return AspectRatio(
      aspectRatio: 914 / 411,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(14),
        child: IgnorePointer(
          child: FittedBox(
            child: SizedBox(
              width: 914,
              height: 411,
              child: ColoredBox(
                color: Colors.black,
                child: Padding(padding: const EdgeInsets.all(14), child: model.render(e, link.config)),
              ),
            ),
          ),
        ),
      ),
    );
  }
}
