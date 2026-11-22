import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'dash_link.dart';

/// One second of engine data.
class LogSample {
  final int t; // seconds since the session started
  final DateTime time;
  final int rpm;
  final double tps;
  final double temp;
  final String source; // FT | SEM FT | DEMO
  /// FuelTech CAN channels by key ([canDataKeys]); empty cells in the CSV when absent.
  final Map<String, double> can;
  const LogSample(this.t, this.time, this.rpm, this.tps, this.temp, this.source, {this.can = const {}});

  double? get map => can['map'];
  double? get oilPress => can['oil'];
  double? get fuelPress => can['fuel'];
  double? get battery => can['batt'];
  double? get lambda => can['lambda'];

  /// Columns after "fonte" follow [canDataKeys]. Files from v1.2 had the first five
  /// (map, oil, fuel, batt, lambda) in the same order, so they still load.
  static final csvHeader = 'tempo_s,hora,rpm,tps_pct,temp_c,fonte,${canDataKeys.join(',')}';

  /// Values are written with full available precision (no rounding to integers).
  String toCsv() {
    final b = StringBuffer('$t,${_hms(time)},$rpm,${_num(tps)},${_num(temp)},$source');
    for (final k in canDataKeys) {
      final v = can[k];
      b.write(',');
      if (v != null) b.write(_num(v));
    }
    return b.toString();
  }

  /// Shortest exact text for a value already rounded by the ECU multiplier (up to 3 decimals).
  static String _num(double v) {
    var s = v.toStringAsFixed(3);
    while (s.contains('.') && (s.endsWith('0') || s.endsWith('.'))) {
      s = s.substring(0, s.length - 1);
    }
    return s;
  }

  static LogSample? fromCsv(String line, DateTime day) {
    final f = line.split(',');
    if (f.length < 6) return null;
    final hms = f[1].split(':');
    if (hms.length != 3) return null;
    final can = <String, double>{};
    for (var i = 0; i < canDataKeys.length && 6 + i < f.length; i++) {
      final v = double.tryParse(f[6 + i]);
      if (v != null) can[canDataKeys[i]] = v;
    }
    return LogSample(
      int.tryParse(f[0]) ?? 0,
      DateTime(day.year, day.month, day.day, int.parse(hms[0]), int.parse(hms[1]), int.parse(hms[2])),
      int.tryParse(f[2]) ?? 0,
      double.tryParse(f[3]) ?? 0,
      double.tryParse(f[4]) ?? 0,
      f[5].trim(),
      can: can,
    );
  }
}

/// Summary statistics of a session (kept in the index so the list loads fast).
class LogStats {
  final int samples;
  final int durationS;
  final int rpmMax;
  final double rpmAvg;
  final double tpsMax, tpsAvg;
  final double tempMax, tempMin, tempAvg;
  final int secondsOverShift; // rpm >= shift limit at recording time
  final int secondsOverTemp; // temp >= alert at recording time

  const LogStats({
    this.samples = 0,
    this.durationS = 0,
    this.rpmMax = 0,
    this.rpmAvg = 0,
    this.tpsMax = 0,
    this.tpsAvg = 0,
    this.tempMax = 0,
    this.tempMin = 0,
    this.tempAvg = 0,
    this.secondsOverShift = 0,
    this.secondsOverTemp = 0,
  });

  static LogStats compute(List<LogSample> s, {required int rpmLimit, required int tempAlert}) {
    if (s.isEmpty) return const LogStats();
    var rpmSum = 0, rpmMax = 0, overShift = 0, overTemp = 0;
    var tpsSum = 0.0, tpsMax = 0.0, tempSum = 0.0, tempMax = -999.0, tempMin = 999.0;
    for (final x in s) {
      rpmSum += x.rpm;
      if (x.rpm > rpmMax) rpmMax = x.rpm;
      tpsSum += x.tps;
      if (x.tps > tpsMax) tpsMax = x.tps;
      tempSum += x.temp;
      if (x.temp > tempMax) tempMax = x.temp;
      if (x.temp < tempMin) tempMin = x.temp;
      if (x.rpm >= rpmLimit) overShift++;
      if (x.temp >= tempAlert) overTemp++;
    }
    final n = s.length;
    return LogStats(
      samples: n,
      durationS: s.last.t + 1,
      rpmMax: rpmMax,
      rpmAvg: rpmSum / n,
      tpsMax: tpsMax,
      tpsAvg: tpsSum / n,
      tempMax: tempMax,
      tempMin: tempMin,
      tempAvg: tempSum / n,
      secondsOverShift: overShift,
      secondsOverTemp: overTemp,
    );
  }

  Map<String, dynamic> toJson() => {
        'samples': samples,
        'durationS': durationS,
        'rpmMax': rpmMax,
        'rpmAvg': rpmAvg,
        'tpsMax': tpsMax,
        'tpsAvg': tpsAvg,
        'tempMax': tempMax,
        'tempMin': tempMin,
        'tempAvg': tempAvg,
        'secondsOverShift': secondsOverShift,
        'secondsOverTemp': secondsOverTemp,
      };

  factory LogStats.fromJson(Map<String, dynamic> j) => LogStats(
        samples: j['samples'] ?? 0,
        durationS: j['durationS'] ?? 0,
        rpmMax: j['rpmMax'] ?? 0,
        rpmAvg: (j['rpmAvg'] ?? 0).toDouble(),
        tpsMax: (j['tpsMax'] ?? 0).toDouble(),
        tpsAvg: (j['tpsAvg'] ?? 0).toDouble(),
        tempMax: (j['tempMax'] ?? 0).toDouble(),
        tempMin: (j['tempMin'] ?? 0).toDouble(),
        tempAvg: (j['tempAvg'] ?? 0).toDouble(),
        secondsOverShift: j['secondsOverShift'] ?? 0,
        secondsOverTemp: j['secondsOverTemp'] ?? 0,
      );
}

/// Running statistics updated sample by sample: O(1) per second and no sample
/// list kept in memory while recording (the samples go straight to the CSV file).
class LogStatsAccumulator {
  final int rpmLimit, tempAlert;
  LogStatsAccumulator({required this.rpmLimit, required this.tempAlert});

  int _n = 0, _rpmSum = 0, _rpmMax = 0, _overShift = 0, _overTemp = 0, _lastT = -1;
  double _tpsSum = 0, _tpsMax = 0, _tempSum = 0, _tempMax = -999, _tempMin = 999;

  void add(LogSample x) {
    _n++;
    _lastT = x.t;
    _rpmSum += x.rpm;
    if (x.rpm > _rpmMax) _rpmMax = x.rpm;
    _tpsSum += x.tps;
    if (x.tps > _tpsMax) _tpsMax = x.tps;
    _tempSum += x.temp;
    if (x.temp > _tempMax) _tempMax = x.temp;
    if (x.temp < _tempMin) _tempMin = x.temp;
    if (x.rpm >= rpmLimit) _overShift++;
    if (x.temp >= tempAlert) _overTemp++;
  }

  int get count => _n;

  LogStats get stats => _n == 0
      ? const LogStats()
      : LogStats(
          samples: _n,
          durationS: _lastT + 1,
          rpmMax: _rpmMax,
          rpmAvg: _rpmSum / _n,
          tpsMax: _tpsMax,
          tpsAvg: _tpsSum / _n,
          tempMax: _tempMax,
          tempMin: _tempMin,
          tempAvg: _tempSum / _n,
          secondsOverShift: _overShift,
          secondsOverTemp: _overTemp,
        );
}

/// A recorded session: metadata in the index + a CSV file with one row per second.
class LogSession {
  final String id; // yyyyMMdd_HHmmss, also the CSV file name
  String name;
  final DateTime start;
  LogStats stats;
  int rpmLimit;
  int tempAlert;

  LogSession({
    required this.id,
    required this.name,
    required this.start,
    this.stats = const LogStats(),
    this.rpmLimit = 6500,
    this.tempAlert = 100,
  });

  Map<String, dynamic> toJson() => {
        'id': id,
        'name': name,
        'start': start.toIso8601String(),
        'stats': stats.toJson(),
        'rpmLimit': rpmLimit,
        'tempAlert': tempAlert,
      };

  factory LogSession.fromJson(Map<String, dynamic> j) => LogSession(
        id: j['id'],
        name: j['name'] ?? j['id'],
        start: DateTime.parse(j['start']),
        stats: LogStats.fromJson(Map<String, dynamic>.from(j['stats'] ?? {})),
        rpmLimit: j['rpmLimit'] ?? 6500,
        tempAlert: j['tempAlert'] ?? 100,
      );
}

/// Records engine statistics once per second while REC is on, and manages saved sessions.
class DataLogger extends ChangeNotifier {
  DataLogger._();
  static final DataLogger instance = DataLogger._();

  final DashLink _link = DashLink.instance;
  final List<LogSession> sessions = [];

  Directory? _dir;
  LogSession? current;
  IOSink? _sink;
  Timer? _timer;
  LogStatsAccumulator? _acc;
  int _tick = 0;
  int _unflushed = 0;

  /// Oldest sessions beyond this count are deleted automatically after each recording.
  int maxSessions = 30;
  static const maxSessionsOptions = [10, 30, 50, 100];

  /// Cached total size of the CSV files (recomputed only when files change).
  int storageBytes = 0;

  bool get isRecording => current != null;
  int get elapsedS => _tick;
  int get currentSamples => _acc?.count ?? 0;
  LogStats get liveStats => _acc?.stats ?? const LogStats();

  Future<Directory> _logsDir() async {
    if (_dir != null) return _dir!;
    final base = await getApplicationDocumentsDirectory();
    final d = Directory('${base.path}/logs');
    if (!await d.exists()) await d.create(recursive: true);
    return _dir = d;
  }

  File _indexFile(Directory d) => File('${d.path}/sessions.json');
  Future<File> csvFile(LogSession s) async => File('${(await _logsDir()).path}/${s.id}.csv');

  Future<void> init() async {
    final d = await _logsDir();
    final idx = _indexFile(d);
    if (await idx.exists()) {
      try {
        final list = jsonDecode(await idx.readAsString()) as List;
        sessions
          ..clear()
          ..addAll(list.map((e) => LogSession.fromJson(Map<String, dynamic>.from(e))));
      } catch (_) {
        // Corrupt index: keep the CSV files, start a fresh list.
      }
    }
    sessions.sort((a, b) => b.start.compareTo(a.start));
    final p = await SharedPreferences.getInstance();
    maxSessions = p.getInt('maxSessions') ?? 30;
    await _cleanOrphans(d);
    await _prune();
    await _refreshStorage();
    notifyListeners();
  }

  Future<void> setMaxSessions(int v) async {
    maxSessions = v;
    (await SharedPreferences.getInstance()).setInt('maxSessions', v);
    await _prune();
    await _refreshStorage();
    notifyListeners();
  }

  /// Delete the oldest sessions beyond [maxSessions].
  Future<void> _prune() async {
    var changed = false;
    while (sessions.length > maxSessions) {
      final old = sessions.removeLast(); // list is newest-first
      final f = await csvFile(old);
      if (await f.exists()) await f.delete();
      changed = true;
    }
    if (changed) await _saveIndex();
  }

  /// CSV files missing from the index (app killed mid-recording) are recovered as
  /// sessions when they hold data, and deleted when empty.
  Future<void> _cleanOrphans(Directory d) async {
    final known = sessions.map((s) => '${s.id}.csv').toSet();
    final idRe = RegExp(r'^(\d{4})(\d{2})(\d{2})_(\d{2})(\d{2})(\d{2})\.csv$');
    var changed = false;
    await for (final e in d.list()) {
      if (e is! File || !e.path.endsWith('.csv')) continue;
      final name = e.uri.pathSegments.last;
      if (known.contains(name)) continue;
      final m = idRe.firstMatch(name);
      if (m == null) {
        await e.delete();
        continue;
      }
      final g = [for (var i = 1; i <= 6; i++) int.parse(m.group(i)!)];
      final s = LogSession(
        id: name.substring(0, name.length - 4),
        name: 'Registro recuperado ${_pad2(g[2])}/${_pad2(g[1])} ${_pad2(g[3])}:${_pad2(g[4])}',
        start: DateTime(g[0], g[1], g[2], g[3], g[4], g[5]),
      );
      final samples = await loadSamples(s);
      if (samples.isEmpty) {
        await e.delete();
        continue;
      }
      s.stats = LogStats.compute(samples, rpmLimit: s.rpmLimit, tempAlert: s.tempAlert);
      sessions.add(s);
      changed = true;
    }
    if (changed) {
      sessions.sort((a, b) => b.start.compareTo(a.start));
      await _saveIndex();
    }
  }

  Future<void> _refreshStorage() async {
    var total = 0;
    for (final s in sessions) {
      final f = await csvFile(s);
      if (await f.exists()) total += await f.length();
    }
    storageBytes = total;
  }

  Future<void> _saveIndex() async {
    final d = await _logsDir();
    await _indexFile(d).writeAsString(jsonEncode(sessions.map((s) => s.toJson()).toList()));
  }

  // ------------------------------------------------------------- recording
  Future<void> start() async {
    if (isRecording) return;
    final now = DateTime.now();
    final id = '${now.year}${_pad2(now.month)}${_pad2(now.day)}_${_pad2(now.hour)}${_pad2(now.minute)}${_pad2(now.second)}';
    final s = LogSession(
      id: id,
      name: 'Registro ${_pad2(now.day)}/${_pad2(now.month)} ${_pad2(now.hour)}:${_pad2(now.minute)}',
      start: now,
      rpmLimit: _link.config.rpmLimit,
      tempAlert: _link.config.tempAlert,
    );
    final file = await csvFile(s);
    _sink = file.openWrite();
    _sink!.writeln(LogSample.csvHeader);
    _acc = LogStatsAccumulator(rpmLimit: s.rpmLimit, tempAlert: s.tempAlert);
    _tick = 0;
    _unflushed = 0;
    current = s;
    _timer = Timer.periodic(const Duration(seconds: 1), (_) => _onTick());
    notifyListeners();
  }

  void _onTick() {
    final s = current;
    if (s == null) return;
    // Only real data is stored: seconds without live data from the ESP32 are skipped,
    // so gaps show up as jumps in tempo_s.
    if (_link.isLive) {
      final e = _link.engine;
      final sample = LogSample(_tick, DateTime.now(), e.rpm, e.tps, e.temp, _link.source, can: e.can);
      _acc?.add(sample);
      _sink?.writeln(sample.toCsv());
      // Flush to disk every 10 s: bounded memory and at most 10 s lost if the app is killed.
      if (++_unflushed >= 10) {
        _unflushed = 0;
        _sink?.flush();
      }
    }
    _tick++;
    notifyListeners();
  }

  Future<LogSession?> stop() async {
    final s = current;
    if (s == null) return null;
    _timer?.cancel();
    _timer = null;
    await _sink?.flush();
    await _sink?.close();
    _sink = null;
    current = null;

    final acc = _acc;
    _acc = null;
    if (acc == null || acc.count == 0) {
      // Nothing recorded (no live data): discard the empty file.
      final f = await csvFile(s);
      if (await f.exists()) await f.delete();
      notifyListeners();
      return null;
    }
    s.stats = acc.stats;
    sessions.insert(0, s);
    await _saveIndex();
    await _prune();
    await _refreshStorage();
    notifyListeners();
    return s;
  }

  // ------------------------------------------------------------ management
  Future<List<LogSample>> loadSamples(LogSession s) async {
    final f = await csvFile(s);
    if (!await f.exists()) return [];
    final lines = await f.readAsLines();
    return lines.skip(1).map((l) => LogSample.fromCsv(l, s.start)).whereType<LogSample>().toList();
  }

  Future<void> rename(LogSession s, String name) async {
    s.name = name.trim().isEmpty ? s.name : name.trim();
    await _saveIndex();
    notifyListeners();
  }

  Future<void> delete(LogSession s) async {
    final f = await csvFile(s);
    if (await f.exists()) await f.delete();
    sessions.remove(s);
    await _saveIndex();
    await _refreshStorage();
    notifyListeners();
  }

  Future<void> deleteAll() async {
    for (final s in List.of(sessions)) {
      final f = await csvFile(s);
      if (await f.exists()) await f.delete();
    }
    sessions.clear();
    await _saveIndex();
    storageBytes = 0;
    notifyListeners();
  }

  /// Total size of all CSV files, in bytes.
  static String _pad2(int v) => v.toString().padLeft(2, '0');
}

String _hms(DateTime t) =>
    '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}:${t.second.toString().padLeft(2, '0')}';

/// "1h 02m 05s" / "02m 05s" / "05s"
String formatDuration(int seconds) {
  final h = seconds ~/ 3600, m = (seconds % 3600) ~/ 60, s = seconds % 60;
  String two(int v) => v.toString().padLeft(2, '0');
  if (h > 0) return '${h}h ${two(m)}m ${two(s)}s';
  if (m > 0) return '${two(m)}m ${two(s)}s';
  return '${two(s)}s';
}

/// "00:12:34" clock for the REC timer.
String formatClock(int seconds) {
  String two(int v) => v.toString().padLeft(2, '0');
  return '${two(seconds ~/ 3600)}:${two((seconds % 3600) ~/ 60)}:${two(seconds % 60)}';
}

@visibleForTesting
String hmsForTest(DateTime t) => _hms(t);
