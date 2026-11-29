import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// How one ESP32 analog input (GPIO33/34/35) is shown.
///
/// The ESP32 sends the voltage at the pin (0-3.3 V). The app turns it into the
/// shown value with a straight line through two points:
///   [vMin] volts -> [outMin]   and   [vMax] volts -> [outMax]
/// e.g. a 0.5-4.5 V pressure sensor behind a divider: 0.33 V = 0 bar, 3.0 V = 10 bar.
class AnalogConfig {
  String name;
  String unit; // 'V' or 'bar'
  double vMin, vMax, outMin, outMax;
  int decimals;
  bool enabled;

  AnalogConfig({
    required this.name,
    this.unit = 'V',
    this.vMin = 0,
    this.vMax = 3.3,
    this.outMin = 0,
    this.outMax = 3.3,
    this.decimals = 2,
    this.enabled = true,
  });

  bool get isBar => unit == 'bar';

  double scale(double volts) {
    final span = vMax - vMin;
    if (span.abs() < 1e-6) return outMin;
    return outMin + (volts - vMin) * (outMax - outMin) / span;
  }

  Map<String, dynamic> toJson() => {
        'name': name, 'unit': unit, 'vMin': vMin, 'vMax': vMax,
        'outMin': outMin, 'outMax': outMax, 'decimals': decimals, 'enabled': enabled,
      };

  factory AnalogConfig.fromJson(Map<String, dynamic> j, AnalogConfig d) => AnalogConfig(
        name: j['name'] as String? ?? d.name,
        unit: j['unit'] as String? ?? d.unit,
        vMin: (j['vMin'] as num?)?.toDouble() ?? d.vMin,
        vMax: (j['vMax'] as num?)?.toDouble() ?? d.vMax,
        outMin: (j['outMin'] as num?)?.toDouble() ?? d.outMin,
        outMax: (j['outMax'] as num?)?.toDouble() ?? d.outMax,
        decimals: (j['decimals'] as num?)?.toInt() ?? d.decimals,
        enabled: j['enabled'] as bool? ?? d.enabled,
      );
}

/// The three analog inputs. Keys in EngineData.can: an1, an2, an3 (raw volts).
class AnalogInputs extends ChangeNotifier {
  AnalogInputs._();
  static final AnalogInputs instance = AnalogInputs._();

  static const pins = [33, 34, 35];
  static const keys = ['an1', 'an2', 'an3'];
  static const _prefKey = 'analogInputs';

  final List<AnalogConfig> inputs = [
    for (var i = 0; i < pins.length; i++) AnalogConfig(name: 'AUX${i + 1}'),
  ];

  Future<void> init() async {
    final raw = (await SharedPreferences.getInstance()).getString(_prefKey);
    if (raw == null) return;
    try {
      final list = jsonDecode(raw) as List;
      for (var i = 0; i < inputs.length && i < list.length; i++) {
        inputs[i] = AnalogConfig.fromJson(Map<String, dynamic>.from(list[i] as Map), inputs[i]);
      }
    } catch (_) {
      // corrupt prefs: keep defaults
    }
    notifyListeners();
  }

  Future<void> save() async {
    await (await SharedPreferences.getInstance())
        .setString(_prefKey, jsonEncode([for (final c in inputs) c.toJson()]));
    notifyListeners();
  }
}
