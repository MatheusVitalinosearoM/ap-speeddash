import 'package:flutter/material.dart';
import 'package:lottie/lottie.dart';

import '../../theme.dart';
import '../../widgets/ap_logo.dart';

/// Brand splash shown while services start (Bluetooth link, logs, layouts, account).
class SplashScreen extends StatelessWidget {
  const SplashScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          TweenAnimationBuilder<double>(
            tween: Tween(begin: 0, end: 1),
            duration: const Duration(milliseconds: 700),
            curve: Curves.easeOutCubic,
            builder: (_, t, child) => Opacity(
              opacity: t,
              child: Transform.translate(offset: Offset(-40 * (1 - t), 0), child: child),
            ),
            child: const ApLogo(height: 84, withName: true),
          ),
          const SizedBox(height: 36),
          SizedBox(
            width: 64,
            height: 64,
            child: Lottie.asset('assets/lottie/loading.json', repeat: true),
          ),
          const SizedBox(height: 12),
          const Text('AP MOTORSPORT', style: TextStyle(color: SD.textFaint, letterSpacing: 4, fontSize: 11)),
        ]),
      ),
    );
  }
}
