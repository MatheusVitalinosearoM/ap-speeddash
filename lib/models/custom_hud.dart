import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme.dart';
import 'channels.dart';

/// Custom HUD (HUD 6 on the ESP32): widgets on a 4 x 4 grid of the 320 x 240 TV screen.
/// Must match HudChannels.h in the firmware (grid size, cell size, styles, spec format).
const hudCols = 4, hudRows = 4, hudMaxWidgets = 10;
const hudX0 = 8.0, hudY0 = 36.0, hudCellW = 76.0, hudCellH = 49.0;

/// leds = row of LED blocks (shift-light look, no number); seg7 = 7-segment digits.
/// Order = firmware HUDC_* values (the index goes in the spec).
enum HudStyle { number, bar, arc, leds, seg7 }

// Short labels: they sit side by side in a segmented button on a phone screen.
const hudStyleNames = {
  HudStyle.number: 'Número',
  HudStyle.bar: 'Barra',
  HudStyle.arc: 'Arco',
  HudStyle.leds: 'LEDs',
  HudStyle.seg7: '7 seg',
};

/// Extra ready-made models built on the custom grid: light (no firmware code per
/// model) and editable like any personal HUD. Applying one sends /hudc set.
class GridModel {
  final String title, subtitle, spec;
  const GridModel(this.title, this.subtitle, this.spec);
}

const gridModels = [
  GridModel('Arrancada', 'Shift light, marcha e 2-step',
      'rpm,0,0,4,1,3,0;gear,0,1,2,2,0,0;rpm,2,1,2,1,0,0;tps,2,2,2,1,1,0;'
          'map,0,3,1,1,0,0;lambda,1,3,1,1,0,2;twoStep,2,3,1,1,0,0;temp,3,3,1,1,0,0'),
  GridModel('Pista', 'LEDs, velocidade e marcha',
      'rpm,0,0,4,1,3,0;speed,0,1,1,2,0,0;gear,1,1,2,2,0,0;lambda,3,1,1,1,0,2;temp,3,2,1,1,0,0;'
          'oil,0,3,1,1,0,0;fuel,1,3,1,1,0,0;batt,2,3,1,1,0,0;tps,3,3,1,1,1,0'),
  GridModel('Turbo', 'Arco grande de pressão (MAP)',
      'map,0,0,4,3,2,0;rpm,0,3,1,1,0,7;tps,1,3,2,1,1,0;lambda,3,3,1,1,0,2'),
  GridModel('Diagnóstico', 'Pressões, temperaturas e sondas',
      'oil,0,0,2,1,1,0;fuel,2,0,2,1,1,0;water,0,1,2,1,1,0;batt,2,1,2,1,1,0;airT,0,2,2,1,1,0;'
          'temp,2,2,2,1,1,0;oilT,0,3,1,1,1,0;lambda,1,3,1,1,1,0;egt,2,3,1,1,1,0;injA,3,3,1,1,1,0'),
  GridModel('Noturno', 'Tudo em vermelho, não ofusca',
      'rpm,0,0,4,2,0,8;rpm,0,2,4,1,3,8;tps,0,3,2,1,0,8;temp,2,3,2,1,0,8'),
  GridModel('Retrô', 'Dígitos de 7 segmentos',
      'rpm,0,0,4,2,4,3;rpm,0,2,4,1,3,3;tps,0,3,2,1,4,3;temp,2,3,2,1,4,3'),
];

/// Accent colors known by the ESP32, in firmware order (ACCENTS in Dashboard.h).
/// A block color k > 0 means ACCENTS[k-1]; 0 means "follow the HUD accent".
const hudAccents = <String, Color>{
  'ciano': Color(0xFF00FFFF),
  'verde': Color(0xFF00FF00),
  'laranja': Color(0xFFFFA500),
  'roxo': Color(0xFFEE82EE),
  'azul': Color(0xFF4AA8FF),
  'branco': Color(0xFFFFFFFF),
  'amarelo': Color(0xFFFFFF00),
  'vermelho': Color(0xFFFF2020),
  'rosa': Color(0xFFFFC0CB),
};

Color? hudBlockColor(int index) =>
    index <= 0 || index > hudAccents.length ? null : hudAccents.values.elementAt(index - 1);

/// Accent of the HUD: a named color or "#rrggbb".
Color hudAccentColor(String name) {
  final named = hudAccents[name];
  if (named != null) return named;
  if (RegExp(r'^#[0-9a-fA-F]{6}$').hasMatch(name)) return Color(0xFF000000 | int.parse(name.substring(1), radix: 16));
  return hudAccents['ciano']!;
}

class HudWidgetSpec {
  String ch;
  int col, row, w, h;
  HudStyle style;
  int color; // 0 = HUD accent, k = hudAccents[k-1]
  HudWidgetSpec(this.ch, this.col, this.row, this.w, this.h, this.style, [this.color = 0]);

  HudWidgetSpec copy() => HudWidgetSpec(ch, col, row, w, h, style, color);

  bool covers(int c, int r) => c >= col && c < col + w && r >= row && r < row + h;

  Rect get rect => Rect.fromLTWH(hudX0 + col * hudCellW, hudY0 + row * hudCellH, w * hudCellW, h * hudCellH);

  String toSpec() => '$ch,$col,$row,$w,$h,${style.index},$color';
}

/// "key,col,row,w,h,style[,color];..." -> widgets (invalid items are skipped).
List<HudWidgetSpec> parseHudSpec(String spec) {
  final out = <HudWidgetSpec>[];
  for (final item in spec.split(';')) {
    final f = item.trim().split(',');
    if ((f.length != 6 && f.length != 7) || !channelById.containsKey(f[0])) continue;
    final n = f.skip(1).map(int.tryParse).toList();
    if (n.any((v) => v == null)) continue;
    final style = n[4]!.clamp(0, HudStyle.values.length - 1);
    final color = n.length > 5 ? n[5]!.clamp(0, hudAccents.length) : 0;
    out.add(HudWidgetSpec(f[0], n[0]!, n[1]!, n[2]!, n[3]!, HudStyle.values[style], color));
  }
  return out;
}

String hudSpecString(List<HudWidgetSpec> widgets) => widgets.map((w) => w.toSpec()).join(';');

/// Null when the layout is valid, otherwise the reason (same rules as the firmware).
String? validateHud(List<HudWidgetSpec> widgets) {
  if (widgets.length > hudMaxWidgets) return 'Máximo de $hudMaxWidgets blocos';
  final used = List.generate(hudRows, (_) => List.filled(hudCols, false));
  for (final w in widgets) {
    if (w.col < 0 || w.row < 0 || w.w < 1 || w.h < 1 || w.col + w.w > hudCols || w.row + w.h > hudRows) {
      return '${channelById[w.ch]?.label ?? w.ch} sai da tela';
    }
    for (var r = w.row; r < w.row + w.h; r++) {
      for (var c = w.col; c < w.col + w.w; c++) {
        if (used[r][c]) return '${channelById[w.ch]?.label ?? w.ch} está em cima de outro bloco';
        used[r][c] = true;
      }
    }
  }
  return null;
}

const defaultHudSpec = 'rpm,0,0,4,2,1,0;tps,0,2,2,1,1,0;temp,2,2,2,1,1,0;map,0,3,1,1,0,0;oil,1,3,1,1,0,0;'
    'batt,2,3,1,1,0,0;lambda,3,3,1,1,0,0';

/// Editable starting points that reproduce each ready-made model on the grid, so any
/// model can be customized (the result is saved as a personal HUD).
const hudTemplates = <int, String>{
  0: 'rpm,0,0,4,2,1,0;tps,0,2,2,2,1,0;temp,2,2,2,2,1,0', // Clássico
  1: 'rpm,0,0,4,3,2,0;tps,0,3,2,1,0,0;temp,2,3,2,1,0,0', // Arco
  2: 'rpm,0,0,4,3,0,0;tps,0,3,2,1,0,0;temp,2,3,2,1,0,0', // Minimal
  3: 'rpm,0,0,4,2,1,0;tps,0,2,4,1,1,0;temp,0,3,4,1,1,0', // Barras
  4: 'tps,0,0,2,3,2,0;rpm,2,0,2,3,2,0;temp,0,3,4,1,1,0', // Duplo relógio
  5: 'rpm,0,0,2,3,0,0;temp,2,0,2,3,0,0;tps,0,3,4,1,1,0', // Cyber
};

/// Sample values used in previews.
const hudPreviewValues = <String, double>{
  'rpm': 5400, 'tps': 62.3, 'temp': 88.5, 'map': 1.12, 'oil': 4.35, 'fuel': 3.02, 'batt': 13.84,
  'lambda': 0.876, 'gear': 3, 'speed': 112.4, 'ign': 24.5, 'airT': 39.2, 'oilT': 96.1, 'injA': 8.42,
  'dutyA': 54.2, 'egt': 742, 'water': 1.08, 'brake': 0, 'flow': 1.86, 'transT': 78.4, 'twoStep': 0,
  'cut': 0, 'fan': 1,
};

/// Value text for 7-segment blocks (same rule as the firmware): whole numbers from 10 up.
String seg7Text(String ch, double v) {
  final c = channelById[ch];
  if (c == null) return '';
  if (ch == 'gear') return v < 0.5 ? 'N' : '${v.round()}';
  if (ch == 'twoStep' || ch == 'fan') return v >= 0.5 ? 'ON' : 'OFF';
  return v.abs() >= 10 ? v.round().toString() : v.toStringAsFixed(c.decimals);
}

/// Draws a custom HUD the way the ESP32 does (same 320x240 geometry), scaled to the widget.
class CustomHudPainter extends CustomPainter {
  final List<HudWidgetSpec> widgets;
  final Color accent;
  final int? selected;
  final bool showGrid;
  final int rpmMax, rpmLimit;
  CustomHudPainter({
    required this.widgets,
    required this.accent,
    this.selected,
    this.showGrid = false,
    this.rpmMax = 8000,
    this.rpmLimit = 6500,
  });

  @override
  void paint(Canvas canvas, Size size) {
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black);
    canvas.save();
    canvas.scale(size.width / 320, size.height / 240);

    _text(canvas, 'AP SPEEDDASH', const Offset(12, 18), 11, accent, align: TextAlign.left);
    canvas.drawLine(const Offset(12, 30), const Offset(308, 30), Paint()..color = const Color(0xFF7B7B7B));

    if (showGrid) {
      final g = Paint()
        ..color = SD.textFaint.withValues(alpha: 0.35)
        ..style = PaintingStyle.stroke
        ..strokeWidth = 0.6;
      for (var r = 0; r < hudRows; r++) {
        for (var c = 0; c < hudCols; c++) {
          canvas.drawRect(Rect.fromLTWH(hudX0 + c * hudCellW, hudY0 + r * hudCellH, hudCellW, hudCellH).deflate(1), g);
        }
      }
    }

    for (var i = 0; i < widgets.length; i++) {
      _widget(canvas, widgets[i], i == selected);
    }
    canvas.restore();
  }

  void _widget(Canvas canvas, HudWidgetSpec w, bool isSelected) {
    final ch = channelById[w.ch];
    if (ch == null) return;
    final b = w.rect;
    final own = hudBlockColor(w.color);
    final accent = own ?? this.accent;
    canvas.drawRRect(
      RRect.fromRectAndRadius(b.deflate(1), const Radius.circular(4)),
      Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = isSelected ? 2.5 : 1
        ..color = isSelected ? SD.accent : (own ?? const Color(0xFF7B7B7B)),
    );
    if (isSelected) {
      canvas.drawRRect(RRect.fromRectAndRadius(b.deflate(1), const Radius.circular(4)),
          Paint()..color = SD.accent.withValues(alpha: 0.12));
    }
    final label = ch.unit.isEmpty ? ch.label : '${ch.label} ${ch.unit}';
    _text(canvas, label, Offset(b.left + 5, b.top + 9), 8, const Color(0xFFC6C6C6), align: TextAlign.left, maxW: b.width - 8);

    final v = hudPreviewValues[w.ch] ?? 0;
    final txt = w.style == HudStyle.seg7 ? seg7Text(w.ch, v) : ch.text(v);
    final max = w.ch == 'rpm' ? rpmMax.toDouble() : ch.max;
    final frac = ((v - ch.min) / (max - ch.min)).clamp(0.0, 1.0);
    Color color(double at) => w.ch == 'rpm'
        ? (at >= rpmLimit ? const Color(0xFFFF2020) : (at >= rpmLimit * 0.8 ? const Color(0xFFFFFF00) : accent))
        : accent;

    if (w.style == HudStyle.leds) {
      final segs = (((b.width - 10) / 14).floor()).clamp(6, 24);
      const gap = 3.0;
      final sw = ((b.width - 10) - (segs - 1) * gap) / segs;
      final top = b.top + 14, h = math.max(4.0, b.height - 14 - 6);
      final lit = (segs * frac).round();
      for (var k = 0; k < segs; k++) {
        canvas.drawRRect(
          RRect.fromRectAndRadius(Rect.fromLTWH(b.left + 5 + k * (sw + gap), top, sw, h), const Radius.circular(2)),
          Paint()..color = k < lit ? color((k + 1) * max / segs) : const Color(0xFF212121),
        );
      }
      return;
    }

    if (w.style == HudStyle.seg7) {
      _seg7(canvas, txt, Rect.fromLTRB(b.left + 4, b.top + 14, b.right - 4, b.bottom - 4), own ?? accent);
      return;
    }

    if (w.style == HudStyle.arc) {
      final r1 = math.min(b.width, b.height - 12) / 2 - 3;
      final r0 = r1 - math.max(4, r1 / 4);
      final c = Offset(b.center.dx, b.top + 12 + (b.height - 12) / 2);
      const segs = 24;
      final step = 270 / segs;
      final lit = (segs * frac).round();
      final p = Paint()
        ..style = PaintingStyle.stroke
        ..strokeWidth = r1 - r0;
      final rect = Rect.fromCircle(center: c, radius: (r0 + r1) / 2);
      for (var k = 0; k < segs; k++) {
        p.color = k < lit ? color((k + 1) * max / segs) : const Color(0xFF212121);
        canvas.drawArc(rect, (135 + k * step + 1) * math.pi / 180, (step - 2) * math.pi / 180, false, p);
      }
      _fitText(canvas, txt, Rect.fromCenter(center: c, width: r0 * 1.3, height: r0 * 1.3), own ?? Colors.white);
    } else {
      final top = b.top + 14;
      final bottom = b.bottom - (w.style == HudStyle.bar ? 12 : 4);
      _fitText(canvas, txt, Rect.fromLTRB(b.left + 4, top, b.right - 4, bottom), own ?? Colors.white);
      if (w.style == HudStyle.bar) {
        final bar = Rect.fromLTWH(b.left + 5, b.bottom - 10, b.width - 10, 5);
        canvas.drawRect(bar, Paint()..color = const Color(0xFF212121));
        canvas.drawRect(Rect.fromLTWH(bar.left, bar.top, bar.width * frac, bar.height), Paint()..color = color(v));
      }
    }
  }

  /// 7-segment digits, same geometry as seg7Text() in the firmware.
  void _seg7(Canvas canvas, String txt, Rect box, Color color) {
    final digits = txt.split('').where((c) => c != '.').length;
    final dots = txt.length - digits;
    if (digits == 0) return;
    final gap = math.max(2.0, box.width / 40);
    final dw = math.min((box.width - dots * 6) / digits - gap, box.height * 0.6);
    final dh = math.min(box.height, dw * 5 / 3);
    final total = digits * (dw + gap) + dots * 6 - gap;
    var x = box.left + (box.width - total) / 2;
    final y = box.top + (box.height - dh) / 2;
    final off = Color.lerp(Colors.black, color, 0.18)!;
    final t = math.max(2.0, math.min(dw, dh) / 6), hh = dh / 2;
    for (final ch in txt.split('')) {
      if (ch == '.') {
        final d = math.max(2.0, dw / 6);
        canvas.drawRect(Rect.fromLTWH(x + 1, y + dh - d, d, d), Paint()..color = color);
        x += 6;
        continue;
      }
      final bits = _segBits[ch] ?? 0;
      final segs = [
        Rect.fromLTWH(x + t, y, dw - 2 * t, t), // a
        Rect.fromLTWH(x + dw - t, y + t, t, hh - t - t / 2), // b
        Rect.fromLTWH(x + dw - t, y + hh + t / 2, t, hh - t - t / 2), // c
        Rect.fromLTWH(x + t, y + dh - t, dw - 2 * t, t), // d
        Rect.fromLTWH(x, y + hh + t / 2, t, hh - t - t / 2), // e
        Rect.fromLTWH(x, y + t, t, hh - t - t / 2), // f
        Rect.fromLTWH(x + t, y + hh - t / 2, dw - 2 * t, t), // g
      ];
      for (var i = 0; i < 7; i++) {
        canvas.drawRRect(RRect.fromRectAndRadius(segs[i], Radius.circular(t / 2)),
            Paint()..color = (bits >> i) & 1 == 1 ? color : off);
      }
      x += dw + gap;
    }
  }

  static const _segBits = {
    '0': 0x3F, '1': 0x06, '2': 0x5B, '3': 0x4F, '4': 0x66, '5': 0x6D, '6': 0x7D, '7': 0x07, '8': 0x7F,
    '9': 0x6F, '-': 0x40, 'N': 0x37, 'O': 0x3F, 'F': 0x71,
  };

  void _fitText(Canvas canvas, String s, Rect box, Color color) {
    var size = box.height * 0.9;
    TextPainter tp;
    do {
      tp = TextPainter(
        text: TextSpan(text: s, style: TextStyle(color: color, fontSize: size, fontWeight: FontWeight.w700, height: 1)),
        textDirection: TextDirection.ltr,
      )..layout();
      size -= 1;
    } while ((tp.width > box.width || tp.height > box.height) && size > 6);
    tp.paint(canvas, box.center - Offset(tp.width / 2, tp.height / 2));
  }

  void _text(Canvas canvas, String s, Offset at, double size, Color color, {TextAlign align = TextAlign.center, double? maxW}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(color: color, fontSize: size, fontWeight: FontWeight.w700, height: 1)),
      textDirection: TextDirection.ltr,
      maxLines: 1,
      ellipsis: '…',
    )..layout(maxWidth: maxW ?? double.infinity);
    final dx = align == TextAlign.left ? at.dx : at.dx - tp.width / 2;
    tp.paint(canvas, Offset(dx, at.dy - tp.height / 2));
  }

  @override
  bool shouldRepaint(CustomHudPainter old) => true;
}
