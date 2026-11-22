import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/channels.dart';

enum TileSize { small, medium, large }

/// One entry of the customizable dashboard: a channel, whether it is shown and its size.
class DashItem {
  final String id;
  bool visible;
  TileSize size;
  DashItem(this.id, {this.visible = true, this.size = TileSize.small});

  Map<String, dynamic> toJson() => {'id': id, 'v': visible, 's': size.index};

  factory DashItem.fromJson(Map<String, dynamic> j) => DashItem(
        j['id'] as String,
        visible: j['v'] as bool? ?? true,
        size: TileSize.values[(j['s'] as int? ?? 0).clamp(0, TileSize.values.length - 1)],
      );
}

/// User layout of the Dashboard tab (saved on the phone).
class DashLayout extends ChangeNotifier {
  DashLayout._();
  static final DashLayout instance = DashLayout._();

  bool showGauge = true; // big RPM tachometer on top
  bool hideEmpty = true; // hide channels the ECU is not sending
  List<DashItem> items = defaults();

  static List<DashItem> defaults() {
    const medium = {'tps', 'temp'};
    const shown = {
      'tps', 'temp', 'map', 'oil', 'fuel', 'batt', 'lambda', 'ign', 'gear', 'speed', 'airT', 'oilT',
    };
    return [
      for (final c in allChannels)
        if (c.id != 'rpm')
          DashItem(
            c.id,
            visible: shown.contains(c.id),
            size: medium.contains(c.id) ? TileSize.medium : TileSize.small,
          ),
      DashItem('rpm', visible: false, size: TileSize.large),
    ];
  }

  Future<void> init() async {
    final p = await SharedPreferences.getInstance();
    showGauge = p.getBool('dash.gauge') ?? true;
    hideEmpty = p.getBool('dash.hideEmpty') ?? true;
    final raw = p.getString('dash.items');
    if (raw != null) {
      try {
        final saved = (jsonDecode(raw) as List).map((e) => DashItem.fromJson(Map<String, dynamic>.from(e)));
        final known = saved.where((i) => channelById.containsKey(i.id)).toList();
        // Channels added in newer versions are appended, hidden.
        for (final c in allChannels) {
          if (!known.any((i) => i.id == c.id)) known.add(DashItem(c.id, visible: false));
        }
        items = known;
      } catch (_) {
        items = defaults();
      }
    }
    notifyListeners();
  }

  Future<void> _save() async {
    final p = await SharedPreferences.getInstance();
    await p.setBool('dash.gauge', showGauge);
    await p.setBool('dash.hideEmpty', hideEmpty);
    await p.setString('dash.items', jsonEncode(items.map((i) => i.toJson()).toList()));
  }

  void update(VoidCallback change) {
    change();
    notifyListeners();
    _save();
  }

  void reorder(int oldIndex, int newIndex) => update(() {
        if (newIndex > oldIndex) newIndex--;
        items.insert(newIndex, items.removeAt(oldIndex));
      });

  void reset() => update(() {
        showGauge = true;
        hideEmpty = true;
        items = defaults();
      });
}
