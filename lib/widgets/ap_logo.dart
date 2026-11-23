import 'package:flutter/material.dart';

/// AP Motorsport red (brand color).
const apRed = Color(0xFFE31B23);

/// Vector AP logo: speed stripes + italic "AP", drawn in code so it stays sharp at
/// any size and needs no image asset. Optional "SpeedDash" wordmark below.
class ApLogo extends StatelessWidget {
  final double height;
  final bool withName;
  final Color color;
  const ApLogo({super.key, this.height = 48, this.withName = false, this.color = apRed});

  @override
  Widget build(BuildContext context) {
    final mark = SizedBox(
      height: height,
      width: height * 1.55,
      child: CustomPaint(painter: _ApMarkPainter(color)),
    );
    if (!withName) return mark;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      mark,
      SizedBox(height: height * 0.18),
      Text.rich(
        TextSpan(children: [
          const TextSpan(text: 'Speed', style: TextStyle(fontWeight: FontWeight.w300)),
          TextSpan(text: 'Dash', style: TextStyle(fontWeight: FontWeight.w900, color: color)),
        ]),
        style: TextStyle(
          color: Colors.white,
          fontSize: height * 0.34,
          letterSpacing: height * 0.02,
          fontStyle: FontStyle.italic,
        ),
      ),
    ]);
  }
}

class _ApMarkPainter extends CustomPainter {
  final Color color;
  _ApMarkPainter(this.color);

  @override
  void paint(Canvas canvas, Size s) {
    final h = s.height, w = s.width;
    final paint = Paint()..color = color;
    const slant = 0.32; // italic shear

    // speed stripes on the left (thin parallelograms, shorter towards the bottom)
    for (var i = 0; i < 4; i++) {
      final y = h * (0.30 + i * 0.13);
      final len = w * (0.36 - i * 0.06);
      final th = h * 0.055;
      final x0 = w * 0.02 + i * w * 0.03;
      final p = Path()
        ..moveTo(x0 + th * slant, y)
        ..lineTo(x0 + len + th * slant, y)
        ..lineTo(x0 + len, y + th)
        ..lineTo(x0, y + th)
        ..close();
      canvas.drawPath(p, paint);
    }

    // italic heavy "AP"
    final tp = TextPainter(
      text: TextSpan(
        text: 'AP',
        style: TextStyle(
          color: color,
          fontSize: h * 0.95,
          fontWeight: FontWeight.w900,
          fontStyle: FontStyle.italic,
          letterSpacing: -h * 0.06,
          height: 1,
        ),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    tp.paint(canvas, Offset(w - tp.width - w * 0.02, (h - tp.height) / 2));
  }

  @override
  bool shouldRepaint(_ApMarkPainter old) => old.color != color;
}
