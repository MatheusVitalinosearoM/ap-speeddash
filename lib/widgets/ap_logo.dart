import 'package:flutter/material.dart';

/// AP Motorsport red (brand color).
const apRed = Color(0xFFE31B23);

/// Official AP Motorsport logo (assets/images/ap_logo.png, transparent background).
/// Optional "SpeedDash" wordmark below.
class ApLogo extends StatelessWidget {
  final double height;
  final bool withName;
  final Color color; // wordmark accent
  const ApLogo({super.key, this.height = 48, this.withName = false, this.color = apRed});

  static const _aspect = 2217 / 1069; // width / height of the logo image

  @override
  Widget build(BuildContext context) {
    final mark = Image.asset(
      'assets/images/ap_logo.png',
      height: height,
      width: height * _aspect,
      fit: BoxFit.contain,
      filterQuality: FilterQuality.medium,
      semanticLabel: 'AP Motorsport',
    );
    if (!withName) return mark;
    return Column(mainAxisSize: MainAxisSize.min, children: [
      mark,
      SizedBox(height: height * 0.18),
      Text.rich(
        TextSpan(children: [
          const TextSpan(text: 'Speed', style: TextStyle(fontWeight: FontWeight.w500)),
          TextSpan(text: 'Dash', style: TextStyle(fontWeight: FontWeight.w700, color: color)),
        ]),
        style: TextStyle(
          fontFamily: 'Chakra Petch',
          fontStyle: FontStyle.italic,
          color: Colors.white,
          fontSize: height * 0.36,
          letterSpacing: -height * 0.002,
          height: 1.0,
        ),
      ),
    ]);
  }
}
