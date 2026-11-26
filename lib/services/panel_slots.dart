import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

/// The user's choice of channel for each field of each full-screen panel.
/// Missing entries fall back to the panel's defaults.
class PanelSlots extends ChangeNotifier {
  PanelSlots._();
  static final PanelSlots instance = PanelSlots._();

  static const _prefKey = 'panelSlots';
  final Map<String, List<String>> _custom = {};

  Future<void> init() async {
    final raw = (await SharedPreferences.getInstance()).getString(_prefKey);
    if (raw == null) return;
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      m.forEach((k, v) => _custom[k] = List<String>.from(v as List));
    } catch (_) {}
    notifyListeners();
  }

  /// Slots for [panelId]: user's choice where valid, else [defaults].
  List<String> resolve(String panelId, List<String> defaults, bool Function(String id) isValid) {
    final c = _custom[panelId];
    return [
      for (var i = 0; i < defaults.length; i++)
        (c != null && i < c.length && isValid(c[i])) ? c[i] : defaults[i],
    ];
  }

  Future<void> set(String panelId, List<String> slots) async {
    _custom[panelId] = List.of(slots);
    await _persist();
  }

  Future<void> reset(String panelId) async {
    _custom.remove(panelId);
    await _persist();
  }

  Future<void> _persist() async {
    await (await SharedPreferences.getInstance()).setString(_prefKey, jsonEncode(_custom));
    notifyListeners();
  }
}
