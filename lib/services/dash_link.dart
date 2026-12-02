import 'dart:async';
import 'dart:collection';
import 'dart:math' as math;

import 'package:flutter/foundation.dart';
import 'package:flutter_classic_bluetooth/flutter_classic_bluetooth.dart';
import 'package:shared_preferences/shared_preferences.dart';

import 'analog_inputs.dart';
import 'ble_uart.dart';
import 'hud_library.dart';

export 'ble_uart.dart' show DashDevice;

/// Keys of the FuelTech CAN fields in a DATA line, in order, starting at field 6.
/// Must match sendTelemetry() in the ESP32 firmware.
const canDataKeys = [
  'map', 'oil', 'fuel', 'batt', 'lambda', 'gear', 'speed', 'ign', 'airT', 'oilT',
  'injA', 'dutyA', 'egt', 'water', 'brake', 'flow', 'transT', 'twoStep', 'cut', 'fan',
];

/// Live engine values reported by the ESP32 ("DATA" lines).
class EngineData {
  final int rpm;
  final double tps;
  final double temp;

  /// FuelTech CAN extras by key (see [canDataKeys]); only the ones the ECU sends.
  final Map<String, double> can;

  const EngineData({this.rpm = 0, this.tps = 0, this.temp = 0, this.can = const {}});

  double? operator [](String key) => can[key];

  double? get map => can['map'];
  double? get oilPress => can['oil'];
  double? get fuelPress => can['fuel'];
  double? get battery => can['batt'];
  double? get lambda => can['lambda'];

  bool get hasCanExtras => can.isNotEmpty;
}

/// Dashboard settings mirrored from the ESP32 ("STATUS" line).
class DashConfig {
  int rpmLimit = 6500;
  int rpmMax = 8000;
  int tempAlert = 100;
  String video = 'NTSC';
  bool demo = false; // the ESP32 boots in FT mode; DEMO only when the user turns it on
  int hud = 0; // HUD layout id on the car screen
  String accent = 'ciano'; // HUD accent color name
  String? hudSpec; // custom HUD layout read from the ESP32 ("HUDC," line)
}

enum LinkState { idle, connecting, connected, error }

enum LogDir { tx, rx, info }

class LogLine {
  final DateTime time;
  final LogDir dir;
  final String text;
  LogLine(this.dir, this.text) : time = DateTime.now();
}

/// Owns the Bluetooth Classic (SPP) link with the ESP32 and the protocol:
///
///   phone -> ESP32 : text commands ending in '\n' (e.g. "/v 3500 40 92")
///   ESP32 -> phone : HELLO,... | `DATA,<s>,<rpm>,<tps>,<temp>,<fonte>` | STATUS,k=v,...
///                    | OK ... | ERR ... | CALC,... | SOMA,... | ECHO,...
class DashLink extends ChangeNotifier {
  DashLink._();
  static final DashLink instance = DashLink._();

  final FlutterClassicBluetooth _bt = FlutterClassicBluetooth();
  BtcConnection? _conn;
  StreamSubscription<String>? _lineSub;
  StreamSubscription<BtcConnectionState>? _stateSub;
  Timer? _liveTimer;

  LinkState state = LinkState.idle;
  String? lastError;
  String? deviceName;
  String? deviceAddress;

  EngineData engine = const EngineData();
  final DashConfig config = DashConfig();
  DateTime? _lastData;
  bool _wasLive = false;

  /// Terminal history: fixed-size ring (oldest lines are dropped in O(1)).
  final ListQueue<LogLine> log = ListQueue<LogLine>();
  static const _maxLog = 200;

  /// Bumped on every log change. The Terminal listens to this instead of the whole
  /// link, so telemetry does not rebuild the console (and vice-versa).
  final ValueNotifier<int> logVersion = ValueNotifier<int>(0);

  /// DATA lines arrive 5x per second; they only go to the log while the Terminal
  /// "DATA" filter is on, so the history is not flooded with telemetry.
  bool logDataLines = false;

  // App preferences
  bool autoConnect = true;
  int telemetryMs = 50; // 20 Hz: near real-time, smooth gauges
  String? savedAddress;
  String? savedName;

  bool get isConnected => state == LinkState.connected;

  /// True while DATA lines keep arriving (last one < 2 s ago).
  bool get isLive =>
      isConnected && _lastData != null && DateTime.now().difference(_lastData!) < const Duration(seconds: 2);

  // ---------------------------------------------------------------- setup
  Future<void> init() async {
    final p = await SharedPreferences.getInstance();
    autoConnect = p.getBool('autoConnect') ?? true;
    telemetryMs = p.getInt('telemetryMs') ?? 50;
    savedAddress = p.getString('deviceAddress');
    savedName = p.getString('deviceName');

    // Re-evaluate the "live" chip once per second, but only rebuild when it flips.
    _liveTimer = Timer.periodic(const Duration(seconds: 1), (_) {
      final live = isLive;
      if (live != _wasLive) {
        _wasLive = live;
        notifyListeners();
      }
    });

    if (autoConnect && savedAddress != null) {
      unawaited(connect(savedAddress!, savedName ?? 'ESP32'));
    }
  }

  // ------------------------------------------------------------ transport
  /// iPhone: BLE (Nordic UART). Android: Bluetooth Classic SPP (as before).
  /// iOS does not allow Classic serial to accessories without Apple MFi hardware.
  static bool get useBle => !kIsWeb && defaultTargetPlatform == TargetPlatform.iOS;
  BleUart? _ble;
  StreamSubscription<String>? _bleLineSub;

  /// Ask for Bluetooth permission and make sure the adapter is on.
  Future<bool> ensureReady() async {
    if (useBle) {
      try {
        if (!await BleUart.isSupported) {
          _fail('Este aparelho não tem Bluetooth LE.');
          return false;
        }
        if (!await BleUart.adapterOn()) {
          _fail('Ligue o Bluetooth e permita o acesso do AP SpeedDash em Ajustes.');
          return false;
        }
        return true;
      } catch (e) {
        _fail('Bluetooth indisponível: ${_short(e)}');
        return false;
      }
    }
    try {
      if (!await _bt.isSupported()) {
        _fail('Este aparelho não tem Bluetooth Classic.');
        return false;
      }
      // connect() cancels any running discovery first, which on Android 12+ needs
      // BLUETOOTH_SCAN as well as BLUETOOTH_CONNECT ("Nearby devices" covers both).
      final perm = await _bt.requestPermissions(permissions: {BtcPermission.scan, BtcPermission.connect});
      if (perm != BtcPermissionStatus.granted && perm != BtcPermissionStatus.notRequired) {
        _fail(perm == BtcPermissionStatus.permanentlyDenied
            ? 'Permissão de Bluetooth negada. Libere em Ajustes do app.'
            : 'Permissão de Bluetooth necessária.');
        return false;
      }
      if (!await _bt.isEnabled()) {
        final on = await _bt.enableBluetooth();
        if (!on) {
          _fail('Ligue o Bluetooth para continuar.');
          return false;
        }
      }
      return true;
    } catch (e) {
      _fail('Bluetooth indisponível: $e');
      return false;
    }
  }

  Future<void> openAppSettings() => _bt.openAppSettings();

  /// Paired (bonded) devices, ESP32 first. On iPhone (BLE) there is no pairing:
  /// this runs a short scan for the ESP32 instead. On failure returns [] and sets [lastError].
  Future<List<DashDevice>> pairedDevices() async {
    if (useBle) return scanDevices();
    if (!await ensureReady()) return [];
    try {
      final list = await _bt.getPairedDevices();
      _addLog(LogDir.info, 'Pareados encontrados: ${list.length}');
      return _sortEspFirst(list.map((d) => DashDevice(d.displayName, d.address)).toList());
    } catch (e) {
      _fail('Erro ao listar pareados: ${_short(e)}');
      return [];
    }
  }

  /// Active scan for nearby devices (needs the "Nearby devices" permission).
  Future<List<DashDevice>> scanDevices() async {
    if (useBle) {
      if (!await ensureReady()) return [];
      try {
        final list = await BleUart.scan();
        _addLog(LogDir.info, 'Busca BLE encontrou: ${list.length}');
        return _sortEspFirst(list);
      } catch (e) {
        _fail('Erro na busca BLE: ${_short(e)}');
        return [];
      }
    }
    try {
      final perm = await _bt.requestPermissions(permissions: {BtcPermission.scan, BtcPermission.connect});
      if (perm != BtcPermissionStatus.granted && perm != BtcPermissionStatus.notRequired) {
        _fail('Permissão "Dispositivos próximos" negada.');
        return [];
      }
      if (!await ensureReady()) return [];
      final list = await _bt.scan(timeout: const Duration(seconds: 10));
      _addLog(LogDir.info, 'Busca encontrou: ${list.length}');
      return _sortEspFirst(list.map((d) => DashDevice(d.displayName, d.address)).toList());
    } catch (e) {
      _fail('Erro na busca: ${_short(e)}');
      return [];
    }
  }

  List<DashDevice> _sortEspFirst(List<DashDevice> list) {
    list.sort((a, b) {
      final ea = a.displayName.toUpperCase().contains('ESP32') ? 0 : 1;
      final eb = b.displayName.toUpperCase().contains('ESP32') ? 0 : 1;
      return ea != eb ? ea - eb : a.displayName.compareTo(b.displayName);
    });
    return list;
  }

  // ----------------------------------------------------------- connection
  Future<void> connect(String address, String name) async {
    if (state == LinkState.connecting) return;
    await disconnect(silent: true);

    state = LinkState.connecting;
    lastError = null;
    deviceName = name;
    deviceAddress = address;
    _addLog(LogDir.info, 'Conectando a $name ($address)...');
    notifyListeners();

    if (!await ensureReady()) return;

    try {
      if (useBle) {
        final ble = BleUart();
        await ble.connect(address);
        _ble = ble;
        _bleLineSub = ble.lines.listen(_onLine);
        ble.onDropped = _onDropped;
      } else {
        final conn = await _bt.connect(address: address, timeout: const Duration(seconds: 12));
        _conn = conn;
        _lineSub = conn.input.lines().listen(
              _onLine,
              onError: (Object e) => _onDropped('Erro na conexão: $e'),
              onDone: () => _onDropped('Conexão encerrada pela Dash.'),
            );
        _stateSub = conn.stateStream.listen((s) {
          if (s == BtcConnectionState.disconnected) _onDropped('Dash desconectada.');
        });
      }

      state = LinkState.connected;
      _addLog(LogDir.info, 'Conectado a $name.');
      final p = await SharedPreferences.getInstance();
      await p.setString('deviceAddress', address);
      await p.setString('deviceName', name);
      savedAddress = address;
      savedName = name;
      notifyListeners();

      // Sync: faster telemetry for smooth gauges, then read current settings.
      await send('/rate $telemetryMs');
      await send('/status');
      await send('/hudc');
      boardName = null;
      await send('/nome'); // firmware >= 1.8.2 answers NOME,<name>

    } catch (e) {
      _conn = null;
      await _ble?.disconnect();
      _ble = null;
      _fail('Não foi possível conectar: ${_short(e)}');
    }
  }

  Future<void> disconnect({bool silent = false}) async {
    if (simulated) {
      _stopSimulator();
      if (!silent) _addLog(LogDir.info, 'Simulador desligado.');
    }
    final ble = _ble;
    _ble = null;
    await _bleLineSub?.cancel();
    _bleLineSub = null;
    if (ble != null) {
      await ble.disconnect();
      if (!silent) _addLog(LogDir.info, 'Desconectado.');
    }
    final conn = _conn;
    _conn = null;
    await _lineSub?.cancel();
    await _stateSub?.cancel();
    _lineSub = null;
    _stateSub = null;
    if (conn != null) {
      try {
        await conn.close();
      } catch (_) {}
      conn.dispose();
      if (!silent) _addLog(LogDir.info, 'Desconectado.');
    }
    if (!silent) {
      state = LinkState.idle;
      _lastData = null;
      notifyListeners();
    }
  }

  void _onDropped(String why) {
    if (_conn == null && _ble == null) return;
    _addLog(LogDir.info, why);
    disconnect(silent: true);
    state = LinkState.idle;
    _lastData = null;
    notifyListeners();
  }

  void _fail(String msg) {
    lastError = msg;
    state = LinkState.error;
    _addLog(LogDir.info, msg);
    notifyListeners();
  }

  String _short(Object e) {
    final s = e.toString();
    return s.length > 120 ? '${s.substring(0, 120)}…' : s;
  }

  // ---------------------------------------------------------- simulator
  /// Virtual Dash for testing without the ESP32 (emulator, bench, demos to
  /// customers). It feeds the same DATA/STATUS lines the firmware sends, so the
  /// whole app (gauges, channels, REC, logs) runs through the real parser.
  bool simulated = false;
  Timer? _simTimer;
  final _sim = _DashSimulator();

  static const simName = 'Dash de teste';

  Future<void> connectSimulator() async {
    await disconnect(silent: true);
    simulated = true;
    deviceName = simName;
    deviceAddress = null;
    boardName = simName;
    lastError = null;
    state = LinkState.connected;
    _addLog(LogDir.info, 'Simulador ligado (sem ESP32).');
    _sim.reset();
    _onLine('HELLO,AP-SpeedDash,simulador');
    _onLine('STATUS,uptime=0s,rx=0,fonte=SIM,video=NTSC,lim=${config.rpmLimit},'
        'max=${config.rpmMax},talerta=${config.tempAlert},hud=${config.hud},cor=${config.accent}');
    _startSimTimer();
    notifyListeners();
  }

  void _startSimTimer() {
    _simTimer?.cancel();
    _simTimer = Timer.periodic(Duration(milliseconds: telemetryMs), (_) {
      _onLine(_sim.next(telemetryMs / 1000.0));
    });
  }

  void _stopSimulator() {
    _simTimer?.cancel();
    _simTimer = null;
    simulated = false;
  }

  /// Answers the commands the firmware would answer, so buttons work in the simulator.
  void _simReply(String command) {
    final parts = command.trim().split(RegExp(r'\s+'));
    final arg = parts.length > 1 ? parts[1] : '';
    switch (parts.first) {
      case '/status':
        _onLine('STATUS,uptime=${_sim.t.round()}s,rx=0,fonte=SIM,video=${config.video},lim=${config.rpmLimit},'
            'max=${config.rpmMax},talerta=${config.tempAlert},hud=${config.hud},cor=${config.accent}');
      case '/rate':
        final ms = int.tryParse(arg);
        if (ms != null) _startSimTimer();
        _onLine('OK rate $arg');
      case '/lim':
        config.rpmLimit = int.tryParse(arg) ?? config.rpmLimit;
        _onLine('OK lim ${config.rpmLimit}');
      case '/max':
        config.rpmMax = int.tryParse(arg) ?? config.rpmMax;
        _onLine('OK max ${config.rpmMax}');
      case '/talerta':
        config.tempAlert = int.tryParse(arg) ?? config.tempAlert;
        _onLine('OK talerta ${config.tempAlert}');
      case '/nome':
        _onLine(arg.isEmpty ? 'NOME,$simName' : 'ERR nome simulador não pode ser renomeado');
      case '/hudc':
        if (config.hudSpec != null) _onLine('HUDC,${config.hudSpec}');
      default:
        _onLine('OK ${command.trim()} (simulador)');
    }
  }

  // ------------------------------------------------------------- rename
  Completer<String>? _renameReply;

  /// Factory Bluetooth name of the firmware.
  static const factoryName = 'ESP32-FT';

  /// Name reported by the board itself (`NOME,` reply). Null with old firmware,
  /// which cannot be renamed, so the app never offers it there.
  String? boardName;

  /// True when the connected Dash still has the factory name: the app offers a name.
  bool get needsNaming => isConnected && boardName == factoryName;

  /// Suggested Bluetooth name from the customer's car: "AP-Gol", "AP-Civic-Si"...
  /// Accents are removed and only letters, digits and '-' are kept (max 24).
  static String suggestName(String? carModel) {
    const from = 'ÁÀÂÃÄáàâãäÉÈÊËéèêëÍÌÎÏíìîïÓÒÔÕÖóòôõöÚÙÛÜúùûüÇçÑñ';
    const to = 'AAAAAaaaaaEEEEeeeeIIIIiiiiOOOOOoooooUUUUuuuuCcNn';
    var s = (carModel ?? '').trim();
    final b = StringBuffer();
    for (final ch in s.split('')) {
      final i = from.indexOf(ch);
      b.write(i >= 0 ? to[i] : ch);
    }
    s = b.toString().replaceAll(RegExp(r'\s+'), '-').replaceAll(RegExp(r'[^A-Za-z0-9-]'), '');
    s = s.replaceAll(RegExp(r'-+'), '-').replaceAll(RegExp(r'^-|-$'), '');
    if (s.isEmpty) return 'AP-SpeedDash';
    final name = 'AP-$s';
    return name.length > 24 ? name.substring(0, 24) : name;
  }

  /// Valid Bluetooth name for the Dash (same rule as the firmware): 1-24 printable
  /// ASCII characters, no accents. Returns an error message or null.
  static String? validateDeviceName(String name) {
    final n = name.trim();
    if (n.isEmpty) return 'Digite um nome.';
    if (n.length > 24) return 'Máximo 24 caracteres.';
    if (!RegExp(r'^[\x20-\x7E]+$').hasMatch(n)) return 'Use só letras sem acento, números, espaço e - _';
    return null;
  }

  /// Renames the Dash's Bluetooth: the ESP32 saves the name and reboots, then the
  /// app reconnects to the same address (the pairing stays, the MAC does not change).
  Future<void> renameDevice(String newName) async {
    final name = newName.trim();
    final err = validateDeviceName(name);
    if (err != null) throw Exception(err);
    final address = deviceAddress;
    if (!isConnected || address == null) throw Exception('Conecte à Dash primeiro.');

    _renameReply = Completer<String>();
    await send('/nome $name');
    final reply = await _renameReply!.future
        .timeout(const Duration(seconds: 4), onTimeout: () => 'TIMEOUT')
        .whenComplete(() => _renameReply = null);
    if (reply == 'TIMEOUT') {
      throw Exception('A Dash não respondeu. Atualize o firmware da ESP32 para usar esta função.');
    }
    if (reply.startsWith('ERR')) throw Exception(reply.substring(4));

    // The ESP32 is rebooting: keep the new name and reconnect when it is back.
    final p = await SharedPreferences.getInstance();
    await p.setString('deviceName', name);
    savedName = name;
    deviceName = name;
    boardName = name;
    _addLog(LogDir.info, 'Nome alterado para "$name". Reconectando...');
    await disconnect(silent: true);
    state = LinkState.connecting;
    notifyListeners();
    await Future<void>.delayed(const Duration(seconds: 4));
    state = LinkState.idle;
    await connect(address, name);
  }

  // ------------------------------------------------------------- protocol
  Future<void> send(String command) async {
    if (simulated && isConnected) {
      _addLog(LogDir.tx, command);
      _simReply(command);
      notifyListeners();
      return;
    }
    final conn = _conn, ble = _ble;
    if ((conn == null && ble == null) || !isConnected) {
      _addLog(LogDir.info, 'Sem conexão: "$command" não enviado.');
      notifyListeners();
      return;
    }
    try {
      if (ble != null) {
        await ble.writeLine(command);
      } else {
        await conn!.output.writeLine(command, newline: '\n');
      }
      _addLog(LogDir.tx, command);
    } catch (e) {
      _addLog(LogDir.info, 'Falha ao enviar: ${_short(e)}');
    }
    notifyListeners();
  }

  void _onLine(String raw) {
    final line = raw.trim();
    if (line.isEmpty) return;

    if (line.startsWith('DATA,')) {
      _parseData(line);
      _addLog(LogDir.rx, line, isData: true);
    } else if (line.startsWith('STATUS,')) {
      _parseStatus(line);
      _addLog(LogDir.rx, line);
    } else if (line.startsWith('NOME,')) {
      boardName = line.substring(5).trim();
      _addLog(LogDir.rx, line);
    } else if (line.startsWith('HUDC,')) {
      config.hudSpec = line.substring(5);
      HudLibrary.instance.importFromDvd(config.hudSpec!);
      _addLog(LogDir.rx, line);
    } else {
      if (line.startsWith('OK modo DEMO')) {
        config.demo = true;
        source = 'DEMO';
      }
      if (line.startsWith('OK modo FT')) {
        config.demo = false;
        source = 'SEM FT';
      }
      // "OK hud 3 barras" / "OK cor laranja"
      final hud = RegExp(r'^OK hud (\d)').firstMatch(line);
      if (hud != null) config.hud = int.parse(hud.group(1)!);
      if (line.startsWith('OK cor ')) config.accent = line.substring(7).trim();
      if (line.startsWith('OK nome ') || line.startsWith('ERR nome')) {
        final c = _renameReply;
        if (c != null && !c.isCompleted) c.complete(line);
      }
      _addLog(LogDir.rx, line);
    }
    notifyListeners();
  }

  /// Data mode reported by the ESP32: FT (FuelTech sending), SEM FT (FT mode but no
  /// CAN data, values are zero) or DEMO (simulation chosen by the user).
  String source = 'SEM FT';

  /// Switch between DEMO and FT mode on the ESP32.
  Future<void> setDemo(bool on) => send(on ? '/demo on' : '/demo off');
  bool get fromFuelTech => source == 'FT';

  // DATA,<uptime_s>,<rpm>,<tps>,<temp>,<fonte>[,<map>,<oil>,<fuel>,<batt>,<lambda>,<gear>,<speed>,<ign>,<air>,<oilT>]
  void _parseData(String line) {
    final f = line.split(',');
    if (f.length < 5) return;
    final can = <String, double>{};
    for (var i = 0; i < canDataKeys.length && 6 + i < f.length; i++) {
      final v = double.tryParse(f[6 + i]);
      if (v != null) can[canDataKeys[i]] = v;
    }
    // Analog inputs GPIO33/34/35 (volts at the pin) come right after the CAN fields.
    final analogStart = 6 + canDataKeys.length;
    for (var i = 0; i < AnalogInputs.keys.length && analogStart + i < f.length; i++) {
      final v = double.tryParse(f[analogStart + i]);
      if (v != null) can[AnalogInputs.keys[i]] = v;
    }
    engine = EngineData(
      rpm: int.tryParse(f[2]) ?? engine.rpm,
      tps: double.tryParse(f[3]) ?? engine.tps,
      temp: double.tryParse(f[4]) ?? engine.temp,
      can: can,
    );
    if (f.length >= 6) {
      source = f[5].trim();
      config.demo = source == 'DEMO';
    }
    _lastData = DateTime.now();
  }

  // STATUS,uptime=12s,rx=3,fonte=DEMO,video=NTSC,lim=6500,max=8000,talerta=100,...
  void _parseStatus(String line) {
    for (final part in line.substring(7).split(',')) {
      final i = part.indexOf('=');
      if (i <= 0) continue;
      final k = part.substring(0, i).trim();
      final v = part.substring(i + 1).trim();
      switch (k) {
        case 'fonte':
          config.demo = v == 'DEMO';
          source = v;
        case 'video':
          config.video = v;
        case 'lim':
          config.rpmLimit = int.tryParse(v) ?? config.rpmLimit;
        case 'max':
          config.rpmMax = int.tryParse(v) ?? config.rpmMax;
        case 'talerta':
          config.tempAlert = int.tryParse(v) ?? config.tempAlert;
        case 'hud':
          config.hud = int.tryParse(v) ?? config.hud;
        case 'cor':
          config.accent = v;
      }
    }
  }

  void _addLog(LogDir dir, String text, {bool isData = false}) {
    if (isData && !logDataLines) return;
    log.addLast(LogLine(dir, text));
    while (log.length > _maxLog) {
      log.removeFirst();
    }
    logVersion.value++;
  }

  // ------------------------------------------------------ app preferences
  Future<void> setAutoConnect(bool v) async {
    autoConnect = v;
    (await SharedPreferences.getInstance()).setBool('autoConnect', v);
    notifyListeners();
  }

  Future<void> setTelemetryMs(int ms) async {
    telemetryMs = ms;
    (await SharedPreferences.getInstance()).setInt('telemetryMs', ms);
    if (isConnected) await send('/rate $ms');
    notifyListeners();
  }

  Future<void> forgetDevice() async {
    await disconnect();
    final p = await SharedPreferences.getInstance();
    await p.remove('deviceAddress');
    await p.remove('deviceName');
    savedAddress = null;
    savedName = null;
    notifyListeners();
  }

  Future<void> resetApp() async {
    await disconnect();
    final p = await SharedPreferences.getInstance();
    await p.clear();
    autoConnect = true;
    telemetryMs = 50;
    savedAddress = null;
    savedName = null;
    log.clear();
    logVersion.value++;
    notifyListeners();
  }

  void clearLog() {
    log.clear();
    logVersion.value++;
  }

  @override
  void dispose() {
    _liveTimer?.cancel();
    disconnect(silent: true);
    super.dispose();
  }
}

/// Synthetic engine for the simulator: idle, then drag-style pulls through the
/// gears with shift cuts, cruising and engine braking, in a ~30 s loop. Values
/// follow each other (boost follows TPS, oil pressure follows RPM, the engine
/// warms up) so gauges and logs look like a real car, not random noise.
class _DashSimulator {
  double t = 0;
  double _rpm = 900, _tps = 0, _temp = 62, _speed = 0, _egt = 380;
  int _gear = 0;
  final _rng = math.Random(7);

  void reset() {
    t = 0;
    _rpm = 900;
    _tps = 0;
    _temp = 62;
    _speed = 0;
    _gear = 0;
    _egt = 380;
  }

  double _noise(double amp) => (_rng.nextDouble() * 2 - 1) * amp;

  String next(double dt) {
    t += dt;
    final phase = t % 30; // 0-5 idle, 5-18 pull, 18-24 cruise, 24-30 decel
    double targetTps;
    if (phase < 5) {
      targetTps = 0;
      _gear = 0;
    } else if (phase < 18) {
      targetTps = 100;
      if (_gear == 0) _gear = 1;
    } else if (phase < 24) {
      targetTps = 22;
    } else {
      targetTps = 0;
    }
    _tps += (targetTps - _tps) * math.min(1, dt * 6);

    final cut = phase >= 5 && phase < 18 && _rpm > 6900 && _gear < 5;
    if (cut) {
      _gear++;
      _rpm -= 2300;
    }
    if (phase >= 24 && _gear > 1 && _rpm < 2200) {
      _gear--;
      _rpm += 1200;
    }

    // RPM climbs slower in high gears; idles at ~900.
    final climb = _gear == 0 ? 0.0 : (_tps / 100) * 3200 / _gear - (100 - _tps) / 100 * 900;
    _rpm = _gear == 0 ? 900 + (_tps * 60) : (_rpm + climb * dt).clamp(900, 7200);
    final rpm = (_rpm + _noise(25)).round();

    _speed = _gear == 0 ? math.max(0, _speed - dt * 15) : _rpm / 1000 * 5.2 * _gear;
    _temp = math.min(92 + _tps / 25, _temp + dt * 0.35);
    _egt += ((380 + _tps * 5.2) - _egt) * math.min(1, dt * 1.5);

    final load = _tps / 100;
    final map = -0.6 + load * 2.1 * math.min(1, _rpm / 4500);
    final lambda = load > 0.7 ? 0.82 + _noise(0.01) : 1.0 + _noise(0.02);
    final ign = 12 + _rpm / 400 - load * 10;
    final inj = 2.2 + load * 9 * math.min(1, _rpm / 3000);
    final duty = (inj * _rpm / 1200).clamp(0, 95);

    String f(double v, [int d = 1]) => v.toStringAsFixed(d);
    // Order must match canDataKeys.
    final can = [
      f(map, 2), f(1.2 + _rpm / 1800 + _noise(0.05)), f(3.0 + _noise(0.04)), f(13.9 + _noise(0.1)),
      f(lambda, 2), '$_gear', f(_speed, 0), f(ign), f(32 + _noise(0.3)), f(_temp - 4),
      f(inj, 2), f(duty.toDouble()), f(_egt, 0), f(0.4 + _noise(0.02), 2), '0', f(load * 180, 0),
      f(_temp - 15), phase >= 4 && phase < 5 ? '1' : '0', cut ? '1' : '0', _temp > 95 ? '1' : '0',
    ];
    // Analog inputs: GPIO33 follows TPS, GPIO34 a slow wave, GPIO35 follows RPM.
    final analog = [
      f(0.4 + _tps / 100 * 2.6, 3),
      f(1.65 + math.sin(t / 3) * 1.2, 3),
      f((_rpm / 7200 * 3.0).clamp(0, 3.3), 3),
    ];
    return 'DATA,${t.round()},$rpm,${f(_tps)},${f(_temp)},SIM,${can.join(',')},${analog.join(',')}';
  }
}
