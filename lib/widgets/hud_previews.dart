import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/custom_hud.dart';

export '../models/custom_hud.dart' show hudAccents, hudAccentColor;
import '../services/dash_link.dart';
import '../theme.dart';

/// HUD layouts available on the ESP32 (must match HUD_NAMES in Dashboard.h).
class HudModel {
  final int id;
  final String key; // sent with /hud
  final String title;
  final String subtitle;
  const HudModel(this.id, this.key, this.title, this.subtitle);
}

const hudModels = [
  HudModel(0, 'classico', 'Clássico', 'RPM grande, barra e painéis'),
  HudModel(1, 'arco', 'Arco', 'Tacômetro 270° com dígitos'),
  HudModel(2, 'minimal', 'Minimal', 'Só o essencial, número gigante'),
  HudModel(3, 'barras', 'Barras', 'RPM, TPS e temp em colunas'),
  HudModel(4, 'duplo', 'Duplo relógio', 'TPS e RPM em mostradores'),
  HudModel(5, 'cyber', 'Cyber', 'Moldura hexagonal e estrada'),
  HudModel(6, 'custom', 'Personalizado', 'Você escolhe valores e posições'),
];

/// Miniature rendering of a HUD layout, drawn in the same 320x240 coordinate
/// space the ESP32 uses, so the preview matches what appears on the car screen.
class HudPreview extends StatelessWidget {
  final int hud;
  final Color accent;
  final int rpm, rpmMax, rpmLimit, tps, temp, tempAlert;
  const HudPreview({
    super.key,
    required this.hud,
    required this.accent,
    this.rpm = 5400,
    this.rpmMax = 8000,
    this.rpmLimit = 6500,
    this.tps = 62,
    this.temp = 88,
    this.tempAlert = 100,
  });

  @override
  Widget build(BuildContext context) {
    return AspectRatio(
      aspectRatio: 4 / 3,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(10),
        child: CustomPaint(painter: _HudPainter(this)),
      ),
    );
  }
}

class _HudPainter extends CustomPainter {
  final HudPreview p;
  _HudPainter(this.p);

  static const off = Color(0xFF212121);
  static const frame = Color(0xFF7B7B7B);
  static const label = Color(0xFFC6C6C6);
  static const white = Colors.white;
  static const red = Color(0xFFFF2020);
  static const yellow = Color(0xFFFFFF00);

  late Canvas c;

  Color rpmColor(double r) => r >= p.rpmLimit ? red : (r >= p.rpmLimit * 0.8 ? yellow : p.accent);
  Color tempColor(int t) =>
      t >= p.tempAlert ? red : (t >= p.tempAlert - 10 ? yellow : (t < 60 ? const Color(0xFF00FFFF) : p.accent));

  void rect(double x, double y, double w, double h, Color col) =>
      c.drawRect(Rect.fromLTWH(x, y, w, h), Paint()..color = col);
  void line(double x0, double y0, double x1, double y1, Color col, [double w = 1.2]) =>
      c.drawLine(Offset(x0, y0), Offset(x1, y1), Paint()
        ..color = col
        ..strokeWidth = w);

  void txt(String s, double x, double y, double size, Color col,
      {TextAlign align = TextAlign.center, FontWeight weight = FontWeight.w700}) {
    final tp = TextPainter(
      text: TextSpan(text: s, style: TextStyle(color: col, fontSize: size, fontWeight: weight, height: 1)),
      textDirection: TextDirection.ltr,
    )..layout();
    final dx = switch (align) { TextAlign.left => x, TextAlign.right => x - tp.width, _ => x - tp.width / 2 };
    tp.paint(c, Offset(dx, y - tp.height / 2));
  }

  void segArc(double cx, double cy, double r0, double r1, int segs, int lit, Color Function(int) colorOf) {
    final step = 270 / segs;
    final paint = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = r1 - r0;
    final rect = Rect.fromCircle(center: Offset(cx, cy), radius: (r0 + r1) / 2);
    for (var i = 0; i < segs; i++) {
      final a0 = (135 + i * step + 1) * math.pi / 180;
      paint.color = i < lit ? colorOf(i) : off;
      c.drawArc(rect, a0, (step - 2) * math.pi / 180, false, paint);
    }
  }

  @override
  void paint(Canvas canvas, Size size) {
    c = canvas;
    canvas.drawRect(Offset.zero & size, Paint()..color = Colors.black);
    canvas.save();
    canvas.scale(size.width / 320, size.height / 240);

    // header
    txt('AP SPEEDDASH', 12, 18, 11, p.accent, align: TextAlign.left);
    txt('DEMO', 262, 18, 11, yellow, align: TextAlign.right);
    c.drawRRect(RRect.fromRectAndRadius(const Rect.fromLTWH(272, 9, 36, 18), const Radius.circular(4)),
        Paint()..color = const Color(0xFF0000FF));
    txt('BT', 290, 18, 10, white);
    line(12, 30, 308, 30, frame);

    switch (p.hud) {
      case 1:
        _arco();
      case 2:
        _minimal();
      case 3:
        _barras();
      case 4:
        _duplo();
      case 5:
        _cyber();
      default:
        _classico();
    }
    canvas.restore();
  }

  void _classico() {
    txt('RPM', 12, 44, 11, label, align: TextAlign.left);
    txt('${p.rpm}', 306, 66, 46, white, align: TextAlign.right);
    const segs = 24;
    final lit = p.rpm * segs ~/ p.rpmMax;
    for (var i = 0; i < segs; i++) {
      rect(16 + i * 12.0, 98, 10, 22, i < lit ? rpmColor((i + 1) * p.rpmMax / segs) : off);
    }
    for (final x in [12.0, 164.0]) {
      c.drawRRect(RRect.fromRectAndRadius(Rect.fromLTWH(x, 140, 144, 88), const Radius.circular(6)),
          Paint()
            ..style = PaintingStyle.stroke
            ..color = frame);
    }
    txt('TPS  %', 20, 152, 11, label, align: TextAlign.left);
    txt('${p.tps}', 84, 186, 40, white);
    rect(20, 212, 128, 8, off);
    rect(20, 212, 128 * p.tps / 100, 8, p.accent);
    txt('TEMP MOTOR', 172, 152, 11, label, align: TextAlign.left);
    txt('${p.temp}', 226, 186, 40, white);
    txt('NORMAL', 236, 216, 11, tempColor(p.temp));
  }

  void _arco() {
    final lit = p.rpm * 30 ~/ p.rpmMax;
    segArc(160, 138, 82, 100, 30, lit, (i) => rpmColor((i + 1) * p.rpmMax / 30));
    txt('${p.rpm}', 160, 128, 44, white);
    txt('RPM', 160, 160, 11, label);
    txt('TPS %', 12, 202, 11, label, align: TextAlign.left);
    txt('${p.tps}', 12, 224, 22, p.accent, align: TextAlign.left);
    txt('TEMP C', 308, 202, 11, label, align: TextAlign.right);
    txt('${p.temp}', 308, 224, 22, tempColor(p.temp), align: TextAlign.right);
  }

  void _minimal() {
    txt('${p.rpm}', 160, 88, 92, white);
    txt('RPM', 160, 144, 11, label);
    rect(16, 162, 288, 12, off);
    rect(16, 162, 288 * p.rpm / p.rpmMax, 12, rpmColor(p.rpm.toDouble()));
    txt('TPS', 16, 196, 11, label, align: TextAlign.left);
    txt('${p.tps}%', 16, 220, 22, p.accent, align: TextAlign.left);
    txt('TEMP', 304, 196, 11, label, align: TextAlign.right);
    txt('${p.temp}C', 304, 220, 22, tempColor(p.temp), align: TextAlign.right);
  }

  void _barras() {
    const xs = [34.0, 130.0, 226.0];
    final fr = [p.rpm / p.rpmMax, p.tps / 100, (p.temp - 40) / (p.tempAlert + 20 - 40)];
    final cols = [rpmColor(p.rpm.toDouble()), p.accent, tempColor(p.temp)];
    final vals = ['${p.rpm}', '${p.tps}', '${p.temp}'];
    final labels = ['RPM', 'TPS %', 'TEMP C'];
    for (var i = 0; i < 3; i++) {
      c.drawRect(Rect.fromLTWH(xs[i] - 3, 59, 66, 146), Paint()
        ..style = PaintingStyle.stroke
        ..color = frame);
      rect(xs[i], 62, 60, 140, off);
      final h = 140 * fr[i].clamp(0.0, 1.0);
      rect(xs[i], 202 - h, 60, h, cols[i]);
      txt(vals[i], xs[i] + 30, 46, 22, white);
      txt(labels[i], xs[i] + 30, 222, 11, label);
    }
  }

  void _duplo() {
    for (final x in [72.0, 248.0]) {
      c.drawCircle(Offset(x, 126), 63, Paint()
        ..style = PaintingStyle.stroke
        ..color = frame);
    }
    segArc(72, 126, 50, 60, 27, p.tps * 27 ~/ 100, (_) => p.accent);
    segArc(248, 126, 50, 60, 27, p.rpm * 27 ~/ p.rpmMax, (i) => rpmColor((i + 1) * p.rpmMax / 27));
    txt('${p.tps}', 72, 122, 24, white);
    txt('TPS %', 72, 148, 11, label);
    txt('${p.rpm}', 248, 122, 24, white);
    txt('RPM', 248, 148, 11, label);
    c.drawRect(const Rect.fromLTWH(149, 64, 22, 116), Paint()
      ..style = PaintingStyle.stroke
      ..color = frame);
    final h = 112 * ((p.temp - 40) / (p.tempAlert + 20 - 40)).clamp(0.0, 1.0);
    rect(151, 66, 18, 112, off);
    rect(151, 178 - h, 18, h, tempColor(p.temp));
    txt('${p.temp}', 160, 52, 12, tempColor(p.temp));
    txt('C', 160, 190, 11, label);
  }

  void _cyber() {
    final pts = [
      const Offset(8, 62), const Offset(36, 36), const Offset(284, 36), const Offset(312, 62),
      const Offset(312, 186), const Offset(288, 228), const Offset(32, 228), const Offset(8, 186),
    ];
    final path = Path()..addPolygon(pts, true);
    c.drawPath(path, Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.5
      ..color = p.accent);
    line(160, 72, 112, 216, p.accent);
    line(160, 72, 208, 216, p.accent);
    line(160, 72, 144, 216, frame);
    line(160, 72, 176, 216, frame);
    for (var y = 120.0; y < 216; y += 32) {
      final half = (y - 72) * 48 / 144;
      line(160 - half, y, 160 + half, y, frame);
    }
    final chev = Path()
      ..moveTo(140, 214)
      ..lineTo(160, 198)
      ..lineTo(180, 214)
      ..lineTo(174, 214)
      ..lineTo(160, 204)
      ..lineTo(146, 214)
      ..close();
    c.drawPath(chev, Paint()..color = p.accent);
    txt((p.rpm / 1000).toStringAsFixed(1), 88, 102, 44, white);
    txt('x1000 r/min', 88, 132, 9, label);
    txt('${p.temp}', 226, 102, 40, white);
    txt('C  motor', 226, 132, 9, label);
    rect(26, 70, 6, 128, off);
    final rh = 128 * p.rpm / p.rpmMax;
    rect(26, 198 - rh, 6, rh, rpmColor(p.rpm.toDouble()));
    rect(288, 70, 6, 128, off);
    final th = 128 * ((p.temp - 40) / (p.tempAlert + 20 - 40)).clamp(0.0, 1.0);
    rect(288, 198 - th, 6, th, tempColor(p.temp));
    txt('TPS', 52, 206, 9, label, align: TextAlign.left);
    rect(74, 203, 50, 6, off);
    rect(74, 203, 50 * p.tps / 100, 6, p.accent);
  }

  @override
  bool shouldRepaint(_HudPainter old) =>
      old.p.hud != p.hud || old.p.accent != p.accent || old.p.rpm != p.rpm || old.p.tps != p.tps ||
      old.p.temp != p.temp || old.p.rpmMax != p.rpmMax || old.p.rpmLimit != p.rpmLimit;
}

/// Gallery card for a model built on the custom grid (preview drawn from its spec).
class GridModelCard extends StatelessWidget {
  final GridModel model;
  final Color accent;
  final bool selected;
  final VoidCallback onTap, onEdit;
  const GridModelCard({
    super.key,
    required this.model,
    required this.accent,
    required this.selected,
    required this.onTap,
    required this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    return _ModelCardFrame(
      title: model.title,
      subtitle: model.subtitle,
      selected: selected,
      onTap: onTap,
      onEdit: onEdit,
      preview: AspectRatio(
        aspectRatio: 4 / 3,
        child: ClipRRect(
          borderRadius: BorderRadius.circular(10),
          child: CustomPaint(painter: CustomHudPainter(widgets: parseHudSpec(model.spec), accent: accent)),
        ),
      ),
    );
  }
}

/// Grid card used in the HUD gallery.
class HudCard extends StatelessWidget {
  final HudModel model;
  final Color accent;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onEdit; // pencil: edit a copy of this model
  const HudCard({
    super.key,
    required this.model,
    required this.accent,
    required this.selected,
    required this.onTap,
    this.onEdit,
  });

  @override
  Widget build(BuildContext context) {
    return _ModelCardFrame(
      title: model.title,
      subtitle: model.subtitle,
      selected: selected,
      onTap: onTap,
      onEdit: onEdit,
      preview: model.id == 6
          ? AspectRatio(
              aspectRatio: 4 / 3,
              child: ClipRRect(
                borderRadius: BorderRadius.circular(10),
                child: CustomPaint(
                  painter: CustomHudPainter(
                    widgets: parseHudSpec(DashLink.instance.config.hudSpec ?? defaultHudSpec),
                    accent: accent,
                  ),
                ),
              ),
            )
          : HudPreview(hud: model.id, accent: accent),
    );
  }
}

class _ModelCardFrame extends StatelessWidget {
  final String title, subtitle;
  final bool selected;
  final VoidCallback onTap;
  final VoidCallback? onEdit;
  final Widget preview;
  const _ModelCardFrame({
    required this.title,
    required this.subtitle,
    required this.selected,
    required this.onTap,
    required this.onEdit,
    required this.preview,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: SD.surfaceHigh,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Container(
          padding: const EdgeInsets.all(8),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(16),
            border: Border.all(color: selected ? SD.accent : Colors.transparent, width: 2),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            // the preview takes the space left by the texts, so the card never overflows
            Expanded(child: Center(child: preview)),
            const SizedBox(height: 8),
            Row(children: [
              Expanded(
                child: Text(title,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(color: SD.text, fontWeight: FontWeight.w700, fontSize: 14)),
              ),
              if (selected) Icon(Icons.check_circle, color: SD.accent, size: 18),
              if (onEdit != null)
                InkResponse(
                  onTap: onEdit,
                  radius: 20,
                  child: const Padding(
                    padding: EdgeInsets.only(left: 6),
                    child: Icon(Icons.edit_outlined, color: SD.textDim, size: 20),
                  ),
                ),
            ]),
            Text(subtitle,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(color: SD.textFaint, fontSize: 11.5)),
          ]),
        ),
      ),
    );
  }
}
