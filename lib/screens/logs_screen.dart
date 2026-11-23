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
            _ChartCard(
              title: 'RPM',
              color: SD.accent,
              values: data.map((e) => e.rpm.toDouble()).toList(),
              times: data.map((e) => e.t).toList(),
              threshold: s.rpmLimit.toDouble(),
              thresholdLabel: 'shift ${s.rpmLimit}',
            ),
            const SizedBox(height: 14),
            _ChartCard(
              title: 'TPS %',
              color: SD.blue,
              values: data.map((e) => e.tps).toList(),
              times: data.map((e) => e.t).toList(),
              fixedMax: 100,
            ),
            const SizedBox(height: 14),
            _ChartCard(
              title: 'TEMPERATURA °C',
              color: SD.green,
              values: data.map((e) => e.temp).toList(),
              times: data.map((e) => e.t).toList(),
              threshold: s.tempAlert.toDouble(),
              thresholdLabel: 'alerta ${s.tempAlert}',
            ),
            // Every FuelTech CAN channel recorded in this session gets its own chart
            for (final (i, key) in canDataKeys.indexed)
              if (data.any((x) => x.can[key] != null)) ...[
                const SizedBox(height: 14),
                _ChartCard(
                  title: '${channelById[key]?.label ?? key} ${channelById[key]?.unit ?? ''}'.trim(),
                  color: [SD.yellow, SD.red, SD.blue, SD.green, SD.accent][i % 5],
                  values: [for (final x in data) if (x.can[key] != null) x.can[key]!],
                  times: [for (final x in data) if (x.can[key] != null) x.t],
                ),
              ],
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

// ================================================================= charts
class _ChartCard extends StatelessWidget {
  final String title;
  final Color color;
  final List<double> values;
  final List<int> times;
  final double? threshold;
  final String? thresholdLabel;
  final double? fixedMax;
  const _ChartCard({
    required this.title,
    required this.color,
    required this.values,
    required this.times,
    this.threshold,
    this.thresholdLabel,
    this.fixedMax,
  });

  @override
  Widget build(BuildContext context) {
    return SectionCard(
      title: title,
      child: SizedBox(
        height: 150,
        child: CustomPaint(
          size: Size.infinite,
          painter: _LinePainter(values, times, color, threshold, thresholdLabel, fixedMax),
        ),
      ),
    );
  }
}

class _LinePainter extends CustomPainter {
  final List<double> v;
  final List<int> t;
  final Color color;
  final double? threshold;
  final String? thresholdLabel;
  final double? fixedMax;
  _LinePainter(this.v, this.t, this.color, this.threshold, this.thresholdLabel, this.fixedMax);

  @override
  void paint(Canvas canvas, Size size) {
    if (v.isEmpty) return;
    const left = 40.0, bottom = 18.0;
    final w = size.width - left, h = size.height - bottom;
    var maxV = fixedMax ?? v.reduce(math.max);
    if (threshold != null) maxV = math.max(maxV, threshold! * 1.05);
    var minV = fixedMax != null ? 0.0 : math.min(0.0, v.reduce(math.min));
    if (maxV <= minV) maxV = minV + 1;
    final tMax = math.max(1, t.last);

    double x(int ti) => left + w * ti / tMax;
    double y(double vi) => h - h * (vi - minV) / (maxV - minV);

    final grid = Paint()
      ..color = SD.outline
      ..strokeWidth = 1;
    final tp = TextPainter(textDirection: TextDirection.ltr);
    for (var i = 0; i <= 4; i++) {
      final gy = h * i / 4;
      canvas.drawLine(Offset(left, gy), Offset(size.width, gy), grid);
      final val = maxV - (maxV - minV) * i / 4;
      // axis labels keep decimals when the range is small (lambda, pressures)
      final span = maxV - minV;
      final axis = span >= 100 ? val.toStringAsFixed(0) : (span >= 10 ? val.toStringAsFixed(1) : val.toStringAsFixed(2));
      tp.text = TextSpan(text: axis, style: const TextStyle(color: SD.textFaint, fontSize: 10));
      tp.layout();
      tp.paint(canvas, Offset(left - tp.width - 6, gy - tp.height / 2));
    }
    // time labels: start / middle / end
    for (final ti in [0, tMax ~/ 2, tMax]) {
      tp.text = TextSpan(text: formatClock(ti), style: const TextStyle(color: SD.textFaint, fontSize: 10));
      tp.layout();
      final px = (x(ti) - tp.width / 2).clamp(left, size.width - tp.width);
      tp.paint(canvas, Offset(px, h + 4));
    }

    if (threshold != null) {
      final ty = y(threshold!);
      final dash = Paint()
        ..color = SD.red.withValues(alpha: 0.7)
        ..strokeWidth = 1;
      for (var dx = left; dx < size.width; dx += 8) {
        canvas.drawLine(Offset(dx, ty), Offset(math.min(dx + 4, size.width), ty), dash);
      }
      if (thresholdLabel != null) {
        tp.text = TextSpan(text: thresholdLabel, style: const TextStyle(color: SD.red, fontSize: 10));
        tp.layout();
        tp.paint(canvas, Offset(size.width - tp.width, ty - tp.height - 2));
      }
    }

    // Downsample to ~1 point per pixel for long sessions.
    final step = math.max(1, v.length ~/ w.round());
    final path = Path()..moveTo(x(t[0]), y(v[0]));
    for (var i = step; i < v.length; i += step) {
      path.lineTo(x(t[i]), y(v[i]));
    }
    path.lineTo(x(t.last), y(v.last));

    final fill = Path.from(path)
      ..lineTo(x(t.last), h)
      ..lineTo(x(t[0]), h)
      ..close();
    canvas.drawPath(
      fill,
      Paint()
        ..shader = LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [color.withValues(alpha: 0.35), color.withValues(alpha: 0.02)],
        ).createShader(Rect.fromLTWH(left, 0, w, h)),
    );
    canvas.drawPath(
      path,
      Paint()
        ..color = color
        ..style = PaintingStyle.stroke
        ..strokeWidth = 2
        ..strokeJoin = StrokeJoin.round,
    );
  }

  @override
  bool shouldRepaint(_LinePainter old) => old.v != v || old.color != color;
}
