import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/custom_hud.dart';

/// One personal HUD saved on the phone.
class SavedHud {
  final String id;
  String name;
  String spec; // "key,col,row,w,h,style,color;..."
  SavedHud({required this.id, required this.name, required this.spec});

  Map<String, dynamic> toJson() => {'id': id, 'name': name, 'spec': spec};
  factory SavedHud.fromJson(Map<String, dynamic> j) =>
      SavedHud(id: j['id'] as String, name: j['name'] as String? ?? 'Meu HUD', spec: j['spec'] as String? ?? '');
}

/// Library of personal HUDs. The ESP32 holds only the active custom layout; the
/// phone keeps every saved version so you can switch between them anytime.
class HudLibrary extends ChangeNotifier {
  HudLibrary._();
  static final HudLibrary instance = HudLibrary._();

  static const maxHuds = 20;

  final List<SavedHud> huds = [];
  String? activeId; // last one sent to the DVD

  Future<void> init() async {
    final p = await SharedPreferences.getInstance();
    final raw = p.getString('hud.library');
    huds.clear();
    if (raw != null) {
      try {
        huds.addAll((jsonDecode(raw) as List).map((e) => SavedHud.fromJson(Map<String, dynamic>.from(e))));
      } catch (_) {}
    }
    activeId = p.getString('hud.active');
    notifyListeners();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setString('hud.library', jsonEncode(huds.map((h) => h.toJson()).toList()));
    if (activeId != null) await p.setString('hud.active', activeId!);
  }

  SavedHud? byId(String? id) => id == null ? null : huds.where((h) => h.id == id).firstOrNull;

  /// Insert or replace; returns the stored item.
  Future<SavedHud> put(SavedHud h) async {
    final i = huds.indexWhere((x) => x.id == h.id);
    if (i >= 0) {
      huds[i] = h;
    } else {
      if (huds.length >= maxHuds) huds.removeAt(0); // bounded: drop the oldest
      huds.add(h);
    }
    await _save();
    notifyListeners();
    return h;
  }

  Future<void> remove(SavedHud h) async {
    huds.removeWhere((x) => x.id == h.id);
    if (activeId == h.id) activeId = null;
    await _save();
    notifyListeners();
  }

  Future<void> markActive(SavedHud h) async {
    activeId = h.id;
    await _save();
    notifyListeners();
  }

  /// Keep the layout that is on the DVD in the library (e.g. one built with an older
  /// app version), so it is never lost when editing. Same layout = not duplicated.
  Future<void> importFromDvd(String spec) async {
    if (spec.isEmpty || spec == defaultHudSpec) return;
    final norm = hudSpecString(parseHudSpec(spec));
    if (huds.any((h) => hudSpecString(parseHudSpec(h.spec)) == norm)) return;
    // a ready-made grid model on the DVD is not a personal HUD: do not copy it
    if (gridModels.any((g) => hudSpecString(parseHudSpec(g.spec)) == norm)) return;
    final h = await put(draft(name: 'HUD do DVD', spec: norm));
    activeId ??= h.id;
    await _save();
  }

  /// New unsaved HUD (id from the clock).
  SavedHud draft({required String name, String spec = defaultHudSpec}) =>
      SavedHud(id: DateTime.now().microsecondsSinceEpoch.toString(), name: name, spec: spec);
}
