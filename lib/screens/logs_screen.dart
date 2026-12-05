import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:share_plus/share_plus.dart';

import '../models/channels.dart';
import '../services/dash_link.dart' show canDataKeys;
import '../services/data_logger.dart';
import '../theme.dart';
import '../widgets/common.dart';
import '../widgets/skeleton.dart';

String _date(DateTime d) =>
    '${d.day.toString().padLeft(2, '0')}/${d.month.toString().padLeft(2, '0')}/${d.year} '
    '${d.hour.toString().padLeft(2, '0')}:${d.minute.toString().padLeft(2, '0')}';

Future<void> _share(BuildContext context, LogSession s) async {
  final f = await DataLogger.instance.csvFile(s);
  if (!await f.exists()) {
    if (context.mounted) showSnack(context, 'Arquivo não encontrado');
    return;
  }
  await SharePlus.instance.share(ShareParams(
    files: [XFile(f.path, mimeType: 'text/csv', name: 'AP-SpeedDash_${s.id}.csv')],
    subject: 'AP SpeedDash - ${s.name}',
    text: '${s.name} · ${formatDuration(s.stats.durationS)} · RPM máx ${s.stats.rpmMax}',
  ));
}

Future<void> _rename(BuildContext context, LogSession s) async {
  final ctrl = TextEditingController(text: s.name);
  final name = await showDialog<String>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: SD.surface,
      title: const Text('Renomear registro'),
      content: TextField(controller: ctrl, autofocus: true),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx), child: const Text('Cancelar')),
        FilledButton(onPressed: () => Navigator.pop(ctx, ctrl.text), child: const Text('Salvar')),
      ],
    ),
  );
  if (name != null) await DataLogger.instance.rename(s, name);
}

Future<bool> _confirmDelete(BuildContext context, String what) async {
  final ok = await showDialog<bool>(
    context: context,
    builder: (ctx) => AlertDialog(
      backgroundColor: SD.surface,
      title: Text('Apagar $what?'),
      content: const Text('Essa ação não pode ser desfeita.'),
      actions: [
        TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancelar')),
        FilledButton(
          style: FilledButton.styleFrom(backgroundColor: SD.red, foregroundColor: Colors.white),
          onPressed: () => Navigator.pop(ctx, true),
          child: const Text('Apagar'),
        ),
      ],
    ),
  );
  return ok == true;
}

// =================================================================== list
class LogsScreen extends StatelessWidget {
  /// True when shown as the "Registros" bottom tab (no back arrow).
  final bool asTab;
  const LogsScreen({super.key, this.asTab = false});

  @override
  Widget build(BuildContext context) {
    final logger = DataLogger.instance;
    return Scaffold(
      appBar: AppBar(
        automaticallyImplyLeading: !asTab,
        title: const Text('Registros de estatística'),
        actions: [
          ListenableBuilder(
            listenable: logger,
            builder: (context, _) => IconButton(
              tooltip: 'Apagar todos',
              onPressed: logger.sessions.isEmpty
                  ? null
                  : () async {
                      if (await _confirmDelete(context, 'todos os registros')) await logger.deleteAll();
                    },
              icon: const Icon(Icons.delete_sweep_outlined),
            ),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: logger,
        builder: (context, _) {
          final list = logger.sessions;
          return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 24), children: [
            Row(children: [
              Expanded(
                child: Text(
                  '${list.length} registro(s) · ${(logger.storageBytes / 1024).toStringAsFixed(1)} KB',
                  style: const TextStyle(color: SD.textFaint),
                ),
              ),
              const Text('Manter últimos ', style: TextStyle(color: SD.textFaint)),
              DropdownButton<int>(
                value: logger.maxSessions,
                dropdownColor: SD.surfaceHigh,
                underline: const SizedBox(),
                items: [
                  for (final v in DataLogger.maxSessionsOptions) DropdownMenuItem(value: v, child: Text('$v')),
                ],
                onChanged: (v) async {
                  if (v == null) return;
                  if (v < list.length &&
                      !await _confirmDelete(context, 'os ${list.length - v} registro(s) mais antigos')) {
                    return;
                  }
                  await logger.setMaxSessions(v);
                },
              ),
            ]),
            if (logger.isRecording) ...[
              const SizedBox(height: 12),
              SectionCard(
                child: Row(children: [
                  const Icon(Icons.fiber_manual_record, color: SD.red),
                  const SizedBox(width: 10),
                  Text('Gravando agora · ${formatClock(logger.elapsedS)}',
                      style: const TextStyle(color: SD.red, fontWeight: FontWeight.w700)),
                ]),
              ),
            ],
            const SizedBox(height: 12),
            if (list.isEmpty)
              const SectionCard(
                child: Text(
                  'Nenhum registro ainda.\nNa aba Dashboard, conecte a Dash e toque no botão REC.',
                  style: TextStyle(color: SD.textDim, height: 1.4),
                ),
              ),
            for (final s in list) ...[
              _SessionCard(session: s),
              const SizedBox(height: 10),
            ],
          ]);
        },
      ),
    );
  }
}

class _SessionCard extends StatelessWidget {
  final LogSession session;
  const _SessionCard({required this.session});

  @override
  Widget build(BuildContext context) {
    final st = session.stats;
    return Material(
      color: SD.surface,
      borderRadius: BorderRadius.circular(SD.radius),
      child: InkWell(
        borderRadius: BorderRadius.circular(SD.radius),
        onTap: () => Navigator.push(context, MaterialPageRoute(builder: (_) => LogDetailScreen(session: session))),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 12, 4, 14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Icon(Icons.insert_chart_outlined, color: SD.accent),
              const SizedBox(width: 10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(session.name,
                      style: const TextStyle(color: SD.text, fontWeight: FontWeight.w700, fontSize: 15.5)),
                  Text('${_date(session.start)} · ${formatDuration(st.durationS)}',
                      style: const TextStyle(color: SD.textFaint, fontSize: 12)),
                ]),
              ),
              PopupMenuButton<String>(
                color: SD.surfaceHigh,
                icon: const Icon(Icons.more_vert, color: SD.textDim),
                onSelected: (v) async {
                  switch (v) {
                    case 'share':
                      await _share(context, session);
                    case 'rename':
                      await _rename(context, session);
                    case 'delete':
                      if (await _confirmDelete(context, '"${session.name}"')) {
                        await DataLogger.instance.delete(session);
                      }
                  }
                },
                itemBuilder: (_) => const [
                  PopupMenuItem(value: 'share', child: Text('Exportar CSV')),
                  PopupMenuItem(value: 'rename', child: Text('Renomear')),
                  PopupMenuItem(value: 'delete', child: Text('Apagar')),
                ],
              ),
            ]),
            const SizedBox(height: 10),
            Row(children: [
              _Mini('RPM máx', '${st.rpmMax}'),
              _Mini('TPS máx', '${st.tpsMax.toStringAsFixed(1)}%'),
              _Mini('Temp máx', '${st.tempMax.toStringAsFixed(1)}°C',
                  color: st.tempMax >= session.tempAlert ? SD.red : null),
              _Mini('Amostras', '${st.samples}'),
            ]),
          ]),
        ),
      ),
    );
  }
}

class _Mini extends StatelessWidget {
  final String label, value;
  final Color? color;
  const _Mini(this.label, this.value, {this.color});

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(label, style: const TextStyle(color: SD.textFaint, fontSize: 11)),
        Text(value, style: TextStyle(color: color ?? SD.text, fontWeight: FontWeight.w700, fontSize: 15)),
      ]),
    );
  }
}

// ================================================================= detail
class LogDetailScreen extends StatefulWidget {
  final LogSession session;
  const LogDetailScreen({super.key, required this.session});

  @override
  State<LogDetailScreen> createState() => _LogDetailScreenState();
}

class _LogDetailScreenState extends State<LogDetailScreen> {
  late final Future<List<LogSample>> _samples = DataLogger.instance.loadSamples(widget.session);
  bool _showTable = false;

  @override
  Widget build(BuildContext context) {
    final s = widget.session;
    return Scaffold(
      appBar: AppBar(
        title: ListenableBuilder(listenable: DataLogger.instance, builder: (_, _) => Text(s.name)),
        actions: [
          IconButton(tooltip: 'Renomear', onPressed: () => _rename(context, s), icon: const Icon(Icons.edit_outlined)),
          IconButton(tooltip: 'Exportar CSV', onPressed: () => _share(context, s), icon: const Icon(Icons.share)),
          IconButton(
            tooltip: 'Apagar',
            onPressed: () async {
              if (await _confirmDelete(context, '"${s.name}"')) {
                await DataLogger.instance.delete(s);
                if (context.mounted) Navigator.pop(context);
              }
            },
            icon: const Icon(Icons.delete_outline),
          ),
        ],
      ),
      body: FutureBuilder<List<LogSample>>(
        future: _samples,
        builder: (context, snap) {
          if (snap.connectionState != ConnectionState.done) {
            // skeleton of the summary + charts while the CSV loads
            return ListView(padding: const EdgeInsets.all(20), children: const [
              Shimmer(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Skeleton(width: 220, height: 12),
                  SizedBox(height: 16),
                  Skeleton(height: 150, radius: 20),
                  SizedBox(height: 14),
                  Skeleton(height: 180, radius: 20),
                  SizedBox(height: 14),
                  Skeleton(height: 180, radius: 20),
                ]),
              ),
            ]);
          }
          final data = snap.data ?? [];
          if (data.isEmpty) {
            return const Center(child: Text('Registro vazio.', style: TextStyle(color: SD.textDim)));
          }
          final st = s.stats;
          return ListView(padding: const EdgeInsets.fromLTRB(20, 8, 20, 24), children: [
            Text('${_date(s.start)} · ${formatDuration(st.durationS)} · ${st.samples} amostras',
                style: const TextStyle(color: SD.textFaint)),
            const SizedBox(height: 14),
            SectionCard(
              title: 'RESUMO',
              child: Column(children: [
                Row(children: [
                  _Mini('RPM máx', '${st.rpmMax}'),
                  _Mini('RPM média', st.rpmAvg.toStringAsFixed(1)),
                  _Mini('Acima shift', formatDuration(st.secondsOverShift),
                      color: st.secondsOverShift > 0 ? SD.yellow : null),
                ]),
                const SizedBox(height: 12),
                Row(children: [
                  _Mini('TPS máx', '${st.tpsMax.toStringAsFixed(1)}%'),
                  _Mini('TPS média', '${st.tpsAvg.toStringAsFixed(2)}%'),
                  const Expanded(child: SizedBox()),
                ]),
                const SizedBox(height: 12),
                Row(children: [
                  _Mini('Temp máx', '${st.tempMax.toStringAsFixed(1)}°C',
                      color: st.tempMax >= s.tempAlert ? SD.red : null),
                  _Mini('Temp mín', '${st.tempMin.toStringAsFixed(1)}°C'),
                  _Mini('Acima alerta', formatDuration(st.secondsOverTemp),
                      color: st.secondsOverTemp > 0 ? SD.red : null),
                ]),
              ]),
            ),
            const SizedBox(height: 14),
            _TelemetryChart(data: data, rpmLimit: s.rpmLimit, tempAlert: s.tempAlert),
            const SizedBox(height: 14),
            SectionCard(
              title: 'SEGUNDO A SEGUNDO',
              child: Column(children: [
                if (!_showTable)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton.icon(
                      onPressed: () => setState(() => _showTable = true),
                      icon: const Icon(Icons.table_rows_outlined),
                      label: Text('Mostrar tabela (${data.length} linhas)'),
                    ),
                  )
                else
                  _SampleTable(samples: data, rpmLimit: s.rpmLimit, tempAlert: s.tempAlert),
              ]),
            ),
          ]);
        },
      ),
    );
  }
}

class _SampleTable extends StatelessWidget {
  final List<LogSample> samples;
  final int rpmLimit, tempAlert;
  const _SampleTable({required this.samples, required this.rpmLimit, required this.tempAlert});

  @override
  Widget build(BuildContext context) {
    const head = TextStyle(color: SD.textFaint, fontSize: 12, fontWeight: FontWeight.w700);
    const cell = TextStyle(color: SD.text, fontSize: 12.5, fontFeatures: [FontFeature.tabularFigures()]);
    Widget row(List<Widget> c) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 3),
          child: Row(children: [for (final w in c) Expanded(child: w)]),
        );
    return Column(children: [
      row(const [Text('TEMPO', style: head), Text('HORA', style: head), Text('RPM', style: head),
        Text('TPS', style: head), Text('TEMP', style: head)]),
      const Divider(),
      SizedBox(
        height: 360,
        child: ListView.builder(
          itemCount: samples.length,
          itemExtent: 24,
          itemBuilder: (_, i) {
            final x = samples[i];
            final h = x.time;
            return row([
              Text(formatClock(x.t), style: cell),
              Text('${h.hour.toString().padLeft(2, '0')}:${h.minute.toString().padLeft(2, '0')}:'
                  '${h.second.toString().padLeft(2, '0')}', style: cell),
              Text('${x.rpm}', style: cell.copyWith(color: x.rpm >= rpmLimit ? SD.red : null)),
              Text('${x.tps.toStringAsFixed(1)}%', style: cell),
              Text('${x.temp.toStringAsFixed(1)}°', style: cell.copyWith(color: x.temp >= tempAlert ? SD.red : null)),
            ]);
          },
        ),
      ),
    ]);
  }
}

// ================================================================= chart
/// One interactive chart for the whole session: pick any channels, drag the time
/// axis to pan, pinch to zoom in/out, double-tap to reset. Each series is
/// normalised to its own session min/max (shown in the legend) so values with
/// very different units (RPM, lambda, °C) read clearly on the same plot.
class _ChartSeries {
  final String id, label, unit;
  final int decimals;
  final Color color;
  final List<int> t; // seconds since session start
  final List<double> v; // aligned to t
  final double min, max;
  _ChartSeries(this.id, this.label, this.unit, this.decimals, this.color, this.t, this.v, this.min, this.max);
}

class _TelemetryChart extends StatefulWidget {
  final List<LogSample> data;
  final int rpmLimit, tempAlert;
  const _TelemetryChart({required this.data, required this.rpmLimit, required this.tempAlert});

  @override
  State<_TelemetryChart> createState() => _TelemetryChartState();
}

class _TelemetryChartState extends State<_TelemetryChart> {
  static final _palette = <Color>[
    SD.accent, SD.blue, SD.green, SD.yellow, SD.red,
    const Color(0xFFB388FF), const Color(0xFF4DD0E1), const Color(0xFFFF8A65), const Color(0xFFF06292),
  ];
  static const _left = 44.0;

  late final List<_ChartSeries> _series;
  final Set<String> _sel = {};
  late double _tMax, _viewStart, _viewSpan;
  double _baseStart = 0, _baseSpan = 0, _baseFocal = 0, _plotW = 1;
  double? _cursorT; // régua: time (s) under the finger, null = off
  double? _heldT; // last régua time, kept after release so the bottom legend can show it statically

  void _setCursor(double dx) {
    final t = (_viewStart + (dx - _left) / _plotW * _viewSpan).clamp(_viewStart, _viewStart + _viewSpan);
    setState(() {
      _cursorT = t;
      _heldT = t;
    });
  }

  @override
  void initState() {
    super.initState();
    final data = widget.data;
    _tMax = math.max(1, data.last.t).toDouble();
    _viewStart = 0;
    _viewSpan = _tMax;

    var ci = 0;
    void add(String id, List<double?> raw) {
      final t = <int>[];
      final v = <double>[];
      for (var i = 0; i < data.length; i++) {
        final x = raw[i];
        if (x != null) {
          t.add(data[i].t);
          v.add(x);
        }
      }
      if (v.isEmpty) return;
      final ch = channelById[id];
      _series.add(_ChartSeries(id, ch?.label ?? id.toUpperCase(), ch?.unit ?? '', ch?.decimals ?? 1,
          _palette[ci++ % _palette.length], t, v, v.reduce(math.min), v.reduce(math.max)));
    }

    _series = [];
    add('rpm', [for (final x in data) x.rpm.toDouble()]);
    add('tps', [for (final x in data) x.tps]);
    add('temp', [for (final x in data) x.temp]);
    for (final k in canDataKeys) {
      if (data.any((x) => x.can[k] != null)) add(k, [for (final x in data) x.can[k]]);
    }
    for (final s in _series.take(3)) {
      _sel.add(s.id); // start with RPM, TPS, TEMP shown
    }
  }

  double get _minSpan => math.max(2.0, _tMax / 600);
  void _reset() => setState(() {
        _viewStart = 0;
        _viewSpan = _tMax;
        _cursorT = null;
        _heldT = null;
      });

  void _onScaleStart(ScaleStartDetails d) {
    _baseStart = _viewStart;
    _baseSpan = _viewSpan;
    _baseFocal = d.localFocalPoint.dx;
  }

  void _onScaleUpdate(ScaleUpdateDetails d) {
    final span = (_baseSpan / d.scale).clamp(_minSpan, _tMax);
    final frac = ((_baseFocal - _left) / _plotW).clamp(0.0, 1.0);
    final focalTime = _baseStart + frac * _baseSpan;
    final dx = d.localFocalPoint.dx - _baseFocal;
    final panTime = -(dx / _plotW) * span;
    final maxStart = (_tMax - span).clamp(0.0, _tMax);
    setState(() {
      _viewSpan = span;
      _viewStart = (focalTime - frac * span + panTime).clamp(0.0, maxStart);
    });
  }

  @override
  Widget build(BuildContext context) {
    final selected = _series.where((s) => _sel.contains(s.id)).toList();
    final zoom = _tMax / _viewSpan;
    final landscape = MediaQuery.of(context).orientation == Orientation.landscape;

    Widget chart(double h) => LayoutBuilder(builder: (context, c) {
          _plotW = math.max(1, c.maxWidth - _left);
          return GestureDetector(
            onScaleStart: _onScaleStart,
            onScaleUpdate: _onScaleUpdate,
            onDoubleTap: _reset,
            onLongPressStart: (d) => _setCursor(d.localPosition.dx),
            onLongPressMoveUpdate: (d) => _setCursor(d.localPosition.dx),
            onLongPressEnd: (_) => setState(() => _cursorT = null),
            child: SizedBox(
              height: h,
              width: c.maxWidth,
              child: CustomPaint(
                  painter: _MultiPainter(selected, _viewStart, _viewSpan, _cursorT ?? _heldT, _cursorT != null)),
            ),
          );
        });

    final topBar = Row(children: [
      Expanded(
        child: Text(
          _cursorT != null
              ? 'régua em ${formatClock(_cursorT!.round())} · solte para voltar'
              : (_viewSpan >= _tMax
                  ? 'arraste = tempo · pinça = zoom · segure = régua'
                  : 'zoom ${zoom.toStringAsFixed(1)}× · segure = régua · 2 toques = resetar'),
          style: TextStyle(color: _cursorT != null ? SD.accent : SD.textFaint, fontSize: 11),
        ),
      ),
      if (_cursorT == null && _viewSpan < _tMax)
        TextButton.icon(
          onPressed: _reset,
          icon: const Icon(Icons.zoom_out_map, size: 16),
          label: const Text('Resetar'),
        ),
    ]);

    // Each channel is a chip. While the régua is held, a selected chip shows its
    // live reading INSIDE the button (in place of the name); release restores the name.
    final chips = Wrap(spacing: 8, runSpacing: 8, children: [
      for (final s in _series)
        FilterChip(
          selected: _sel.contains(s.id),
          showCheckmark: false,
          backgroundColor: SD.surfaceHigh,
          selectedColor: s.color.withValues(alpha: 0.25),
          side: BorderSide(color: _sel.contains(s.id) ? s.color : SD.outline),
          label: Text(
            (_cursorT != null && _sel.contains(s.id)) ? _fmtVal(s, _valueAt(s, _cursorT!)) : s.label,
            style: TextStyle(
                color: _sel.contains(s.id) ? s.color : SD.textDim,
                fontWeight: FontWeight.w700,
                fontSize: 12,
                fontFeatures: const [FontFeature.tabularFigures()]),
          ),
          onSelected: (on) => setState(() {
            if (on) {
              _sel.add(s.id);
            } else {
              _sel.remove(s.id);
            }
          }),
        ),
    ]);

    // Bottom legend: static names + session mín/máx. After the régua is released,
    // the value where it stopped stays here as a static reading (per channel).
    Widget legend() {
      if (selected.isEmpty) {
        return const Padding(
          padding: EdgeInsets.only(top: 12),
          child: Text('Selecione ao menos um canal acima.', style: TextStyle(color: SD.textFaint, fontSize: 12)),
        );
      }
      return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (_heldT != null)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text('valor em ${formatClock(_heldT!.round())}',
                style: const TextStyle(color: SD.textDim, fontSize: 11, fontWeight: FontWeight.w700)),
          ),
        for (final s in selected)
          Padding(
            padding: const EdgeInsets.only(bottom: 4),
            child: Row(children: [
              Container(width: 10, height: 10, decoration: BoxDecoration(color: s.color, shape: BoxShape.circle)),
              const SizedBox(width: 8),
              Expanded(child: Text(s.label, style: const TextStyle(color: SD.text, fontSize: 12.5))),
              if (_heldT != null) ...[
                Text(_fmtVal(s, _valueAt(s, _heldT!)),
                    style: TextStyle(
                        color: s.color,
                        fontSize: 12.5,
                        fontWeight: FontWeight.w700,
                        fontFeatures: const [FontFeature.tabularFigures()])),
                const SizedBox(width: 10),
              ],
              Text('mín ${s.min.toStringAsFixed(s.decimals)} · máx ${s.max.toStringAsFixed(s.decimals)} ${s.unit}'.trim(),
                  style: const TextStyle(
                      color: SD.textFaint, fontSize: 12, fontFeatures: [FontFeature.tabularFigures()])),
            ]),
          ),
      ]);
    }

    final controls = Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [topBar, const Divider(height: 18), chips, const SizedBox(height: 12), legend()],
    );

    return SectionCard(
      title: 'GRÁFICO',
      // Landscape (phone sideways): chart and stats side by side so the readings
      // are not squeezed into a thin strip under a short, wide chart.
      child: landscape
          ? SizedBox(
              height: 300,
              child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Expanded(flex: 3, child: chart(300)),
                const SizedBox(width: 16),
                Expanded(flex: 2, child: SingleChildScrollView(child: controls)),
              ]),
            )
          : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              chart(260),
              const SizedBox(height: 6),
              controls,
            ]),
    );
  }

  String _fmtVal(_ChartSeries s, double? v) =>
      v == null ? '—' : '${v.toStringAsFixed(s.decimals)}${s.unit.isEmpty ? '' : ' ${s.unit}'}';
}

/// Value of a series at time [t] (seconds), linearly interpolated between the two
/// neighbouring samples so the régua glides exactly along the drawn line.
double? _valueAt(_ChartSeries s, double t) {
  final ts = s.t;
  if (ts.isEmpty) return null;
  if (t <= ts.first) return s.v.first;
  if (t >= ts.last) return s.v.last;
  var lo = 0, hi = ts.length - 1;
  while (lo + 1 < hi) {
    final mid = (lo + hi) >> 1;
    if (ts[mid] <= t) {
      lo = mid;
    } else {
      hi = mid;
    }
  }
  final t0 = ts[lo].toDouble(), t1 = ts[hi].toDouble();
  if (t1 == t0) return s.v[lo];
  final f = (t - t0) / (t1 - t0);
  return s.v[lo] + (s.v[hi] - s.v[lo]) * f;
}

class _MultiPainter extends CustomPainter {
  final List<_ChartSeries> series;
  final double viewStart, viewSpan;
  final double? cursorT; // where the marker sits (live finger, or frozen after release)
  final bool live; // true while the finger is down (brighter line); false = frozen marker
  _MultiPainter(this.series, this.viewStart, this.viewSpan, this.cursorT, this.live);

  @override
  void paint(Canvas canvas, Size size) {
    const left = 44.0, bottom = 20.0;
    final w = size.width - left, h = size.height - bottom;
    final grid = Paint()
      ..color = SD.outline
      ..strokeWidth = 1;
    for (var i = 0; i <= 4; i++) {
      final gy = h * i / 4;
      canvas.drawLine(Offset(left, gy), Offset(size.width, gy), grid);
    }
    final vgrid = Paint()
      ..color = SD.outline.withValues(alpha: 0.4)
      ..strokeWidth = 1;
    for (var i = 1; i <= 4; i++) {
      final gx = left + w * i / 4;
      canvas.drawLine(Offset(gx, 0), Offset(gx, h), vgrid);
    }

    final tp = TextPainter(textDirection: TextDirection.ltr);
    for (final frac in [0.0, 0.5, 1.0]) {
      final tsec = (viewStart + viewSpan * frac).round();
      tp.text = TextSpan(text: formatClock(tsec), style: const TextStyle(color: SD.textFaint, fontSize: 10));
      tp.layout();
      final px = (left + w * frac - tp.width / 2).clamp(left, size.width - tp.width);
      tp.paint(canvas, Offset(px, h + 5));
    }

    if (series.isEmpty) return;
    final viewEnd = viewStart + viewSpan;
    canvas.save();
    canvas.clipRect(Rect.fromLTWH(left, 0, w, h));
    for (final s in series) {
      final span = s.max - s.min;
      double x(int t) => left + w * (t - viewStart) / viewSpan;
      double y(double v) => span <= 0 ? h / 2 : h - h * (v - s.min) / span;
      final step = math.max(1, s.v.length ~/ math.max(1, w.round()));
      final path = Path();
      var started = false;
      for (var i = 0; i < s.v.length; i += step) {
        if (s.t[i] < viewStart - viewSpan || s.t[i] > viewEnd + viewSpan) continue;
        final px = x(s.t[i]), py = y(s.v[i]);
        if (!started) {
          path.moveTo(px, py);
          started = true;
        } else {
          path.lineTo(px, py);
        }
      }
      canvas.drawPath(
        path,
        Paint()
          ..color = s.color
          ..style = PaintingStyle.stroke
          ..strokeWidth = 2
          ..strokeJoin = StrokeJoin.round,
      );
    }
    // régua: vertical line + a dot on each series at the cursor time
    if (cursorT != null && cursorT! >= viewStart && cursorT! <= viewEnd) {
      final cx = left + w * (cursorT! - viewStart) / viewSpan;
      canvas.drawLine(Offset(cx, 0), Offset(cx, h),
          Paint()..color = SD.text.withValues(alpha: live ? 0.65 : 0.35)..strokeWidth = 1);
      for (final s in series) {
        final v = _valueAt(s, cursorT!);
        if (v == null) continue;
        final span = s.max - s.min;
        final py = span <= 0 ? h / 2 : h - h * (v - s.min) / span;
        canvas.drawCircle(Offset(cx, py), 4, Paint()..color = s.color);
        canvas.drawCircle(Offset(cx, py), 4,
            Paint()..color = Colors.white..style = PaintingStyle.stroke..strokeWidth = 1.5);
      }
    }
    canvas.restore();
  }

  @override
  bool shouldRepaint(_MultiPainter old) =>
      old.viewStart != viewStart ||
      old.viewSpan != viewSpan ||
      old.series != series ||
      old.cursorT != cursorT ||
      old.live != live;
}
