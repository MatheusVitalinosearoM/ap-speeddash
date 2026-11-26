import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../services/analog_inputs.dart';
import '../services/dash_link.dart';
import '../theme.dart';

/// One value that can be placed on the customizable dashboard.
class Channel {
  final String id;
  final String label;
  final String unit;
  final int decimals;
  final double min, max; // range for the bar
  final double? Function(EngineData e) read;

  /// Optional alert color for the current value (null = normal).
  final Color? Function(double v, EngineData e, DashConfig cfg)? alert;

  /// Display text override (e.g. gear "N", switches "ON/OFF").
  final String Function(double v)? format;

  const Channel({
    required this.id,
    required this.label,
    required this.unit,
    required this.decimals,
    required this.min,
    required this.max,
    required this.read,
    this.alert,
    this.format,
  });

  String text(double v) => format != null ? format!(v) : v.toStringAsFixed(decimals);
}

String _onOff(double v) => v >= 0.5 ? 'ON' : 'OFF';

/// Every channel the app knows. The first three always come from the ESP32; the rest
/// come from the FuelTech CAN and only have values when the ECU sends them.
final List<Channel> allChannels = [
  Channel(
    id: 'rpm', label: 'RPM', unit: 'rpm', decimals: 0, min: 0, max: 8000,
    read: (e) => e.rpm.toDouble(),
    alert: (v, e, c) => v >= c.rpmLimit ? SD.red : (v >= c.rpmLimit * 0.8 ? SD.yellow : null),
  ),
  Channel(id: 'tps', label: 'TPS', unit: '%', decimals: 1, min: 0, max: 100, read: (e) => e.tps),
  Channel(
    id: 'temp', label: 'TEMP MOTOR', unit: '°C', decimals: 1, min: 40, max: 130,
    read: (e) => e.temp,
    alert: (v, e, c) => v >= c.tempAlert ? SD.red : (v >= c.tempAlert - 10 ? SD.yellow : null),
  ),
  Channel(id: 'map', label: 'MAP', unit: 'bar', decimals: 2, min: -1, max: 3, read: (e) => e['map']),
  Channel(
    id: 'oil', label: 'PRESSÃO ÓLEO', unit: 'bar', decimals: 2, min: 0, max: 8, read: (e) => e['oil'],
    alert: (v, e, c) => v < 1.0 && e.rpm > 1500 ? SD.red : null,
  ),
  Channel(id: 'fuel', label: 'PRESSÃO COMB.', unit: 'bar', decimals: 2, min: 0, max: 8, read: (e) => e['fuel']),
  Channel(
    id: 'batt', label: 'BATERIA', unit: 'V', decimals: 2, min: 10, max: 15, read: (e) => e['batt'],
    alert: (v, e, c) => v < 12.0 ? SD.yellow : null,
  ),
  Channel(id: 'lambda', label: 'LAMBDA', unit: 'λ', decimals: 3, min: 0.6, max: 1.3, read: (e) => e['lambda']),
  Channel(
    id: 'gear', label: 'MARCHA', unit: '', decimals: 0, min: 0, max: 6, read: (e) => e['gear'],
    format: (v) => v <= 0 ? 'N' : v.toStringAsFixed(0),
  ),
  Channel(id: 'speed', label: 'VELOCIDADE', unit: 'km/h', decimals: 1, min: 0, max: 300, read: (e) => e['speed']),
  Channel(id: 'ign', label: 'PONTO', unit: '°', decimals: 1, min: -10, max: 50, read: (e) => e['ign']),
  Channel(id: 'airT', label: 'TEMP AR', unit: '°C', decimals: 1, min: 0, max: 100, read: (e) => e['airT']),
  Channel(
    id: 'oilT', label: 'TEMP ÓLEO', unit: '°C', decimals: 1, min: 40, max: 150, read: (e) => e['oilT'],
    alert: (v, e, c) => v >= 120 ? SD.red : null,
  ),
  Channel(id: 'injA', label: 'INJEÇÃO A', unit: 'ms', decimals: 2, min: 0, max: 25, read: (e) => e['injA']),
  Channel(
    id: 'dutyA', label: 'DUTY INJ. A', unit: '%', decimals: 1, min: 0, max: 100, read: (e) => e['dutyA'],
    alert: (v, e, c) => v >= 85 ? SD.red : null,
  ),
  Channel(
    id: 'egt', label: 'EGT', unit: '°C', decimals: 0, min: 0, max: 1100, read: (e) => e['egt'],
    alert: (v, e, c) => v >= 900 ? SD.red : null,
  ),
  Channel(id: 'water', label: 'PRESSÃO ÁGUA', unit: 'bar', decimals: 2, min: 0, max: 3, read: (e) => e['water']),
  Channel(id: 'brake', label: 'PRESSÃO FREIO', unit: 'bar', decimals: 2, min: 0, max: 100, read: (e) => e['brake']),
  Channel(id: 'flow', label: 'FLUXO COMB.', unit: 'L/min', decimals: 2, min: 0, max: 10, read: (e) => e['flow']),
  Channel(id: 'transT', label: 'TEMP CÂMBIO', unit: '°C', decimals: 1, min: 20, max: 150, read: (e) => e['transT']),
  Channel(
    id: 'twoStep', label: '2-STEP', unit: '', decimals: 0, min: 0, max: 1, read: (e) => e['twoStep'], format: _onOff,
    alert: (v, e, c) => v >= 0.5 ? SD.yellow : null,
  ),
  Channel(
    id: 'cut', label: 'CORTE ECU', unit: '%', decimals: 0, min: 0, max: 100, read: (e) => e['cut'],
    alert: (v, e, c) => v > 0 ? SD.red : null,
  ),
  Channel(id: 'fan', label: 'VENTOINHA', unit: '', decimals: 0, min: 0, max: 1, read: (e) => e['fan'], format: _onOff),
  for (var i = 0; i < AnalogInputs.keys.length; i++) AnalogChannel(i),
];

/// ESP32 analog input (GPIO33/34/35). Name, unit and scale come from the user's
/// settings (Configurações > Entradas analógicas), so they are read live.
class AnalogChannel extends Channel {
  final int index;
  AnalogChannel(this.index)
      : super(
          id: AnalogInputs.keys[index],
          label: '',
          unit: '',
          decimals: 2,
          min: 0,
          max: 1,
          read: (e) {
            final v = e[AnalogInputs.keys[index]];
            return v == null ? null : AnalogInputs.instance.inputs[index].scale(v);
          },
        );

  AnalogConfig get _cfg => AnalogInputs.instance.inputs[index];

  @override
  String get label => _cfg.name.toUpperCase();
  @override
  String get unit => _cfg.unit;
  @override
  int get decimals => _cfg.decimals;
  @override
  double get min => math.min(_cfg.outMin, _cfg.outMax);
  @override
  double get max => math.max(_cfg.outMin, _cfg.outMax);
}

final Map<String, Channel> channelById = {for (final c in allChannels) c.id: c};
